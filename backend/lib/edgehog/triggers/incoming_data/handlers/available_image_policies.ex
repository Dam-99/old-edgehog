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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableImagePolicies do
  @moduledoc """
  Available ImagePolicies handler.

  Broadcasts device-reported image policy availability updates on `Edgehog.PubSub`
  without persisting per-device deployment records.
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Devices

  @doc """
  Returns the `Edgehog.PubSub` topic for a device's image policy availability updates.
  """
  @spec topic(integer(), String.t()) :: String.t()
  def topic(device_id, registry_id) do
    "devices:#{device_id}:image_policies:#{registry_id}"
  end

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context

    with {:ok, registry_id} <- parse_path(event.path),
         {:ok, status} <- parse_status(event.value),
         {:ok, device} <- Devices.fetch_device_by_identity(device_id, realm_id, tenant: tenant) do
      payload = %{
        device_id: device.id,
        astarte_device_id: device.device_id,
        registry_id: registry_id,
        status: status,
        tenant_id: tenant.tenant_id
      }

      Phoenix.PubSub.broadcast(
        Edgehog.PubSub,
        topic(device.id, registry_id),
        {:image_policy_status_updated, payload}
      )
    end
  end

  defp parse_path(path) when is_binary(path) do
    case String.split(path, "/") do
      ["", registry_id, "status"] when registry_id != "" -> {:ok, registry_id}
      _ -> {:error, :invalid_event_path}
    end
  end

  defp parse_path(_), do: {:error, :invalid_event_path}

  defp parse_status(nil), do: {:ok, :unset}
  defp parse_status("Present"), do: {:ok, :present}
  defp parse_status("Missing"), do: {:ok, :missing}
  defp parse_status("Error"), do: {:ok, :error}
  defp parse_status(_), do: {:error, :invalid_status}
end
