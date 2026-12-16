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

defmodule Edgehog.Devices.Device.Changes.SyncImagePolicies do
  @moduledoc """
  Syncs active user-defined image policies that are not present on the connecting device.
  """

  use Ash.Resource.Change

  alias Edgehog.Audit.AuditService
  alias Edgehog.Containers
  alias Edgehog.Devices

  @impl Ash.Resource.Change
  def change(changeset, _opts, %{tenant: tenant}) do
    Ash.Changeset.after_transaction(changeset, fn _changeset, result ->
      with {:ok, device} <- result, do: sync(device, tenant)
      result
    end)
  end

  defp sync(device, tenant) do
    with {:ok, [_ | _] = policies} <- Containers.list_user_defined_image_policies(tenant: tenant),
         {:ok, %{capabilities: caps} = device} <- Ash.load(device, :capabilities, tenant: tenant),
         true <- :image_policies in caps,
         {:ok, %{available_image_policies: available}} when is_list(available) <-
           Ash.load(device, :available_image_policies, tenant: tenant) do
      present = MapSet.new(for %{id: id, status: :present} <- available, do: id)

      policies
      |> Enum.reject(&MapSet.member?(present, &1.registry_id))
      |> Enum.each(&send_image_policy(device, &1, tenant))
    else
      {:ok, %{available_image_policies: nil}} ->
        AuditService.warning(
          "Failed to fetch available image policies for device #{device.device_id}",
          tenant: tenant,
          metadata: %{device_id: device.id, astarte_device_id: device.device_id}
        )

      _ ->
        :ok
    end
  end

  defp send_image_policy(device, image_policy, tenant) do
    with {:error, reason} <- Devices.send_image_policy(device, image_policy, tenant: tenant) do
      AuditService.warning(
        "Failed to sync image policy #{image_policy.registry_id} to device #{device.device_id}: #{inspect(reason)}",
        tenant: tenant,
        metadata: %{
          device_id: device.id,
          astarte_device_id: device.device_id,
          registry_id: image_policy.registry_id,
          error: inspect(reason)
        }
      )
    end
  end
end
