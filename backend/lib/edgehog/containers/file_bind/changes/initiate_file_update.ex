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

defmodule Edgehog.Containers.FileBind.Changes.InitiateFileUpdate do
  @moduledoc false
  use Ash.Resource.Change

  alias Edgehog.Containers.FileBind.Storage, as: FileBindStorage
  alias Edgehog.Files
  alias Edgehog.Files.FileDownloadRequest.Provisioner, as: FileDownloadRequestProvisioner

  @impl Ash.Resource.Change
  def change(%Ash.Changeset{valid?: false} = changeset, _opts, _context), do: changeset

  def change(changeset, _opts, context) do
    opts = Ash.Scope.to_opts(context)

    changeset
    |> Ash.Changeset.before_action(&prepare_update_resources(&1, context, opts))
    |> Ash.Changeset.after_transaction(&start_provisioning(&1, &2, opts))
  end

  defp prepare_update_resources(changeset, context, opts) do
    file_bind = changeset.data
    storage_key = Ash.Changeset.get_argument(changeset, :storage_key)

    permissions = %{
      file_mode: resolve_permission(changeset, file_bind, :file_mode),
      user_id: resolve_permission(changeset, file_bind, :user_id),
      group_id: resolve_permission(changeset, file_bind, :group_id)
    }

    with {:ok, target_file_id, changeset} <- ensure_target_file_id(changeset, opts),
         {:ok, fdr} <- create_file_download_request(changeset, file_bind, permissions, context) do
      update_params = %{
        file_download_request_id: fdr.id,
        status: :downloading,
        storage_key: storage_key,
        file_move_request: %{
          device_id: file_bind.device_id,
          source_file_id: fdr.id,
          destination_file_id: target_file_id,
          source_file_download_request_id: fdr.id,
          force: true
        }
      }

      changeset
      |> Ash.Changeset.manage_relationship(:updates, [update_params], type: :create)
      |> Ash.Changeset.put_context(:file_download_request, fdr)
    else
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
    end
  end

  defp ensure_target_file_id(%{data: %{target_file_id: id}} = changeset, _opts)
       when is_binary(id) do
    {:ok, id, changeset}
  end

  defp ensure_target_file_id(changeset, opts) do
    case Ash.load(changeset.data, :resolved_target_file_id, opts) do
      {:ok, %{resolved_target_file_id: target_file_id}} when is_binary(target_file_id) ->
        {:ok, target_file_id,
         Ash.Changeset.force_change_attribute(changeset, :target_file_id, target_file_id)}

      {:ok, _file_bind} ->
        {:error, "file bind has no resolvable target file on the device"}

      {:error, error} ->
        {:error, error}
    end
  end

  defp create_file_download_request(changeset, file_bind, permissions, context) do
    fdr_opts =
      Ash.Scope.to_opts(context,
        context: %{run_provisioner: false, warn_on_transaction_hooks?: false},
        load: [:tenant]
      )

    case Ash.Changeset.get_argument(changeset, :file_id) do
      file_id when is_binary(file_id) ->
        params =
          Map.merge(permissions, %{
            file_id: file_id,
            device_id: file_bind.device_id,
            destination_type: :storage
          })

        Files.create_managed_file_download_request(params, fdr_opts)

      nil ->
        storage_key = Ash.Changeset.get_argument(changeset, :storage_key)
        file_path = FileBindStorage.file_path(changeset.to_tenant, file_bind.id, storage_key)

        with {:ok, %{get_url: url}} <- FileBindStorage.read_presigned_url(file_path) do
          upload_args =
            Map.take(changeset.arguments, [
              :file_name,
              :uncompressed_file_size_bytes,
              :digest,
              :encoding
            ])

          params =
            %{
              url: url,
              encoding: "",
              destination_type: :storage,
              device_id: file_bind.device_id
            }
            |> Map.merge(upload_args)
            |> Map.merge(permissions)

          Files.create_file_bind_file_download_request(params, fdr_opts)
        end
    end
  end

  defp start_provisioning(changeset, {:ok, file_bind}, opts) do
    fdr = changeset.context[:file_download_request]

    case FileDownloadRequestProvisioner.provision(fdr, fdr.tenant) do
      {:ok, _pid} ->
        {:ok, file_bind}

      {:error, reason} ->
        _ =
          Files.fail_file_download_pending_moves(
            fdr,
            %{
              response_messages: ["Failed to start file download provisioner: #{inspect(reason)}"]
            },
            opts
          )

        {:error, reason}
    end
  end

  defp start_provisioning(_changeset, result, _opts), do: result

  defp resolve_permission(changeset, file_bind, key) do
    case Ash.Changeset.fetch_argument(changeset, key) do
      {:ok, nil} -> Map.get(file_bind, key)
      {:ok, val} -> val
      :error -> Map.get(file_bind, key)
    end
  end
end
