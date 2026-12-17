#
# This file is part of Edgehog.
#
# Copyright 2026 SECO Mind Srl
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# SPDX-License-Identifier: Apache-2.0
#

defmodule Edgehog.Containers.FileBind.Update.Changes.CompleteUpdate do
  @moduledoc false
  use Ash.Resource.Change

  alias Edgehog.Containers
  alias Edgehog.Containers.FileBind
  alias Edgehog.Containers.FileBind.Storage, as: FileBindStorage
  alias Edgehog.Files.FileDownloadRequest

  @impl Ash.Resource.Change
  def change(%Ash.Changeset{valid?: false} = changeset, _opts, _context), do: changeset

  def change(changeset, _opts, context) do
    opts = Ash.Scope.to_opts(context)

    changeset
    |> Ash.Changeset.before_action(&load_dependencies(&1, opts))
    |> Ash.Changeset.after_action(&apply_to_file_bind(&1, &2, opts))
    |> Ash.Changeset.after_transaction(&finalize_after_commit/2)
  end

  defp load_dependencies(changeset, opts) do
    case Ash.load(changeset.data, [:file_bind, :file_download_request], opts) do
      {:ok,
       %{file_bind: %FileBind{} = file_bind, file_download_request: %FileDownloadRequest{} = fdr}} ->
        changeset
        |> Ash.Changeset.put_context(:file_bind, file_bind)
        |> Ash.Changeset.put_context(:file_download_request, fdr)

      {:ok, _update} ->
        Ash.Changeset.add_error(
          changeset,
          "file bind or download request not found for update"
        )

      {:error, error} ->
        Ash.Changeset.add_error(changeset, error)
    end
  end

  defp apply_to_file_bind(changeset, update, opts) do
    file_bind = changeset.context[:file_bind]
    fdr = changeset.context[:file_download_request]

    attrs =
      fdr
      |> Map.take([
        :file_name,
        :uncompressed_file_size_bytes,
        :digest,
        :encoding,
        :file_mode,
        :user_id,
        :group_id
      ])
      |> Map.merge(%{
        file_download_request_id: update.file_download_request_id,
        storage_key: update.storage_key,
        uploaded: not is_nil(update.storage_key)
      })

    with {:ok, _updated_bind} <- Containers.apply_file_bind_update(file_bind, attrs, opts) do
      {:ok, update}
    end
  end

  defp finalize_after_commit(changeset, {:ok, update} = result) do
    cleanup_old_object(changeset.to_tenant, update, changeset.context[:file_bind])
    result
  end

  defp finalize_after_commit(_changeset, result), do: result

  defp cleanup_old_object(
         tenant_id,
         update,
         %FileBind{uploaded: true, storage_key: old_storage_key}
       ) do
    if is_nil(update.storage_key) or old_storage_key != update.storage_key do
      old_path = FileBindStorage.file_path(tenant_id, update.file_bind_id, old_storage_key)
      _ = FileBindStorage.delete(old_path)
    end

    :ok
  end

  defp cleanup_old_object(_tenant_id, _update, _file_bind), do: :ok
end
