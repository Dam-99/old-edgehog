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

defmodule Edgehog.Triggers.IncomingData.Handlers.ImagePolicyEvent do
  @moduledoc """
  ImagePolicy Event handler.

  Broadcasts device-reported image policy lifecycle events on `Edgehog.PubSub`.
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Devices

  @doc """
  Returns the `Edgehog.PubSub` topic for a device's image policy lifecycle events.
  """
  @spec topic(integer(), String.t()) :: String.t()
  def topic(device_id, registry_id) do
    "devices:#{device_id}:image_policy_events:#{registry_id}"
  end

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, timestamp: timestamp, tenant: tenant} = context

    with {:ok, registry_id} <- parse_path(event.path),
         {:ok, parsed_event} <- parse_value(event.value, timestamp),
         {:ok, device} <- Devices.fetch_device_by_identity(device_id, realm_id, tenant: tenant) do
      payload =
        Map.merge(parsed_event, %{
          device_id: device.id,
          astarte_device_id: device.device_id,
          registry_id: registry_id,
          tenant_id: tenant.tenant_id
        })

      Phoenix.PubSub.broadcast(
        Edgehog.PubSub,
        topic(device.id, registry_id),
        {:image_policy_event, payload}
      )
    end
  end

  defp parse_path(path) when is_binary(path) do
    case String.split(path, "/") do
      ["", registry_id] when registry_id != "" -> {:ok, registry_id}
      _ -> {:error, :invalid_event_path}
    end
  end

  defp parse_path(_), do: {:error, :invalid_event_path}

  defp parse_value(%{"status" => status} = value, timestamp) do
    with {:ok, parsed_status} <- parse_status(status) do
      {:ok,
       %{
         status: parsed_status,
         message: Map.get(value, "message", "") || "",
         add_info: Map.get(value, "addInfo", []) || [],
         timestamp: timestamp
       }}
    end
  end

  defp parse_value(_value, _timestamp), do: {:error, :invalid_event_value}

  defp parse_status("Created"), do: {:ok, :created}
  defp parse_status("Removed"), do: {:ok, :removed}
  defp parse_status("Error"), do: {:ok, :error}
  defp parse_status(_), do: {:error, :invalid_status}
end
