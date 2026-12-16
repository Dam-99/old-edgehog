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

defmodule Edgehog.Devices.Device.Changes.SyncPublicKeys do
  @moduledoc """
  Syncs active user-defined public keys that are not present on the connecting device.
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
    with {:ok, [_ | _] = public_keys} <- Containers.list_user_defined_public_keys(tenant: tenant),
         {:ok, %{capabilities: caps} = device} <- Ash.load(device, :capabilities, tenant: tenant),
         true <- :public_keys in caps,
         {:ok, %{available_public_keys: available}} when is_list(available) <-
           Ash.load(device, :available_public_keys, tenant: tenant) do
      present = MapSet.new(for %{id: id, status: :present} <- available, do: id)

      public_keys
      |> Enum.reject(&MapSet.member?(present, &1.fingerprint))
      |> Enum.each(&send_public_key(device, &1, tenant))
    else
      {:ok, %{available_public_keys: nil}} ->
        AuditService.warning(
          "Failed to fetch available public keys for device #{device.device_id}",
          tenant: tenant,
          metadata: %{device_id: device.id, astarte_device_id: device.device_id}
        )

      _ ->
        :ok
    end
  end

  defp send_public_key(device, public_key, tenant) do
    with {:error, reason} <- Devices.send_public_key(device, public_key, tenant: tenant) do
      AuditService.warning(
        "Failed to sync public key #{public_key.fingerprint} to device #{device.device_id}: #{inspect(reason)}",
        tenant: tenant,
        metadata: %{
          device_id: device.id,
          astarte_device_id: device.device_id,
          fingerprint: public_key.fingerprint,
          error: inspect(reason)
        }
      )
    end
  end
end
