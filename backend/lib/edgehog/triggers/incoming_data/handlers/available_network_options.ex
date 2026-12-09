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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableNetworkOptions do
  @moduledoc """
  Available NetworkOptions handler
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Containers
  alias Edgehog.Devices

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context

    device = Devices.fetch_device_by_identity!(device_id, realm_id, tenant: tenant)

    case String.split(event.path, "/") do
      ["", network_option_id, "status"] ->
        handle_network_option_event(network_option_id, event.value, device, tenant)

      _ ->
        {:error, :invalid_event_path}
    end
  end

  defp handle_network_option_event(network_option_id, value, device, tenant) do
    network_option = Containers.fetch_network_option!(network_option_id, tenant: tenant)

    network_option =
      Ash.load!(network_option, [container_deployment: [:device_id]], tenant: tenant)

    if network_option.container_deployment.device_id != device.id do
      {:error, :device_mismatch}
    else
      update_network_option(network_option, value, tenant)
    end
  end

  defp update_network_option(network_option, nil, tenant) do
    Containers.destroy_network_option!(network_option, tenant: tenant)
    {:ok, network_option}
  end

  defp update_network_option(network_option, "Present", tenant) do
    Containers.mark_network_option_as_available(network_option, tenant: tenant)
  end

  defp update_network_option(network_option, "Error", tenant) do
    Containers.mark_network_option_as_unavailable(network_option, tenant: tenant)
  end

  defp update_network_option(_network_option, value, _tenant) do
    {:error, {:unsupported_status, value}}
  end
end
