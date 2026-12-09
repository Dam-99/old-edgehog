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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeys do
  @moduledoc """
  Available PublicKeys handler.

  Registers unknown device-reported public keys as fingerprint-only `PublicKey`
  records when present and broadcasts availability updates on `Edgehog.PubSub`
  without persisting per-device deployment records.
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Containers
  alias Edgehog.Devices

  @doc """
  Returns the `Edgehog.PubSub` topic for a device's public key availability updates.
  """
  @spec topic(integer(), String.t()) :: String.t()
  def topic(device_id, key_id) do
    "devices:#{device_id}:public_keys:#{key_id}"
  end

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context

    with {:ok, key_id} <- parse_path(event.path),
         {:ok, status} <- parse_status(event.value),
         {:ok, device} <- Devices.fetch_device_by_identity(device_id, realm_id, tenant: tenant),
         :ok <- maybe_register_public_key(status, key_id, tenant) do
      payload = %{
        device_id: device.id,
        astarte_device_id: device.device_id,
        key_id: key_id,
        status: status,
        tenant_id: tenant.tenant_id
      }

      Phoenix.PubSub.broadcast(
        Edgehog.PubSub,
        topic(device.id, key_id),
        {:public_key_status_updated, payload}
      )
    end
  end

  defp maybe_register_public_key(:present, key_id, tenant) do
    case Containers.register_device_public_key(key_id, tenant: tenant) do
      {:ok, _public_key} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_register_public_key(_status, _key_id, _tenant), do: :ok

  defp parse_path(path) when is_binary(path) do
    case String.split(path, "/") do
      ["", key_id, "status"] when key_id != "" -> {:ok, key_id}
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
