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

defmodule Edgehog.Containers.FileBind.Changes.HandleFileBindDeletion do
  @moduledoc """
  Deletes the bucket object(s) uploaded for a file bind and any in-flight
  or recorded uploaded file bind updates when the file bind is destroyed.
  """
  use Ash.Resource.Change

  alias Edgehog.Containers.FileBind.Storage, as: FileBindStorage

  @impl Ash.Resource.Change
  def change(%Ash.Changeset{valid?: false} = changeset, _opts, _context), do: changeset

  def change(changeset, _opts, _context) do
    Ash.Changeset.after_transaction(changeset, &delete_objects/2)
  end

  defp delete_objects(changeset, {:ok, file_bind} = result) do
    tenant_id = changeset.to_tenant

    file_bind.active_update_storage_keys
    |> then(fn keys -> if file_bind.uploaded, do: [file_bind.storage_key | keys], else: keys end)
    |> Enum.uniq()
    |> Enum.each(fn key ->
      # Best effort cleanup
      _ = tenant_id |> FileBindStorage.file_path(file_bind.id, key) |> FileBindStorage.delete()
    end)

    result
  end

  defp delete_objects(_changeset, result), do: result
end
