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

defmodule Edgehog.Files.FileUploadRequest.Changes.ExtractFileBindData do
  @moduledoc """
  Extracts target storage file ID and device from an available `FileBind`
  for initiating a device-to-server file upload request.
  """
  use Ash.Resource.Change

  alias Edgehog.Containers

  @impl Ash.Resource.Change
  def change(%Ash.Changeset{valid?: false} = changeset, _opts, _context), do: changeset

  def change(changeset, _opts, context) do
    file_bind_id = Ash.Changeset.get_argument(changeset, :file_bind_id)

    loads = [
      :resolved_target_file_id,
      device: [:device_id, :appengine_client, :capabilities, :file_transfer_capabilities]
    ]

    opts = Ash.Scope.to_opts(context, load: loads)

    case Containers.fetch_file_bind(file_bind_id, opts) do
      {:ok, file_bind} -> apply_file_bind(changeset, file_bind)
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
    end
  end

  defp apply_file_bind(changeset, file_bind) do
    cond do
      file_bind.state != :available ->
        Ash.Changeset.add_error(changeset,
          field: :state,
          message: "file bind must be available on the device before it can be downloaded"
        )

      not supports_storage_upload?(file_bind.device) ->
        Ash.Changeset.add_error(changeset,
          field: :device,
          message: "device does not support downloading storage files (:file_transfer_read)"
        )

      file_bind.resolved_target_file_id in [nil, ""] ->
        Ash.Changeset.add_error(changeset,
          field: :target_file_id,
          message: "file bind has no resolvable target file on the device"
        )

      true ->
        changeset
        |> Ash.Changeset.manage_relationship(:device, file_bind.device, type: :append)
        |> Ash.Changeset.change_attribute(:source, file_bind.resolved_target_file_id)
    end
  end

  defp supports_storage_upload?(%{
         capabilities: capabilities,
         file_transfer_capabilities: %{device_to_server: %{storage: storage}}
       })
       when is_list(capabilities) and not is_nil(storage) do
    :file_transfer_read in capabilities
  end

  defp supports_storage_upload?(_device), do: false
end
