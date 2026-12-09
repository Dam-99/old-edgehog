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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableNetworks do
  @moduledoc """
  Available Networks handler
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Containers
  alias Edgehog.Devices

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context

    device = Devices.fetch_device_by_identity!(device_id, realm_id, tenant: tenant)

    event.path
    |> String.split("/")
    |> handle_property(event.value, device.id, tenant)
  end

  defp handle_property(["", network_id, "created"], value, device_id, tenant),
    do: handle_created(network_id, value, device_id, tenant)

  defp handle_property(["", network_id, "status"], value, device_id, tenant) do
    with {:ok, status} <- parse_status(value) do
      update_network_deployment(network_id, device_id, %{status: status}, tenant)
    end
  end

  defp handle_property(
         ["", network_id, "statusIpam", "subnets", "key"],
         value,
         device_id,
         tenant
       ),
       do: update_network_deployment(network_id, device_id, %{status_ipam_subnets: value}, tenant)

  defp handle_property(
         ["", network_id, "statusIpam", "subnets", "ipsInUse"],
         value,
         device_id,
         tenant
       ),
       do:
         update_network_deployment(
           network_id,
           device_id,
           %{status_ipam_ips_in_use: value},
           tenant
         )

  defp handle_property(
         ["", network_id, "statusIpam", "subnets", "dynamicIpsAvailable"],
         value,
         device_id,
         tenant
       ),
       do:
         update_network_deployment(
           network_id,
           device_id,
           %{status_ipam_dynamic_ips_available: value},
           tenant
         )

  defp handle_property(["", network_id, "ipam", "config", "subnets"], value, device_id, tenant),
    do: update_network_deployment(network_id, device_id, %{ipam_config_subnets: value}, tenant)

  defp handle_property(["", network_id, "ipam", "config", "ipRanges"], value, device_id, tenant),
    do: update_network_deployment(network_id, device_id, %{ipam_config_ip_ranges: value}, tenant)

  defp handle_property(["", network_id, "ipam", "config", "gateways"], value, device_id, tenant),
    do: update_network_deployment(network_id, device_id, %{ipam_config_gateways: value}, tenant)

  defp handle_property(_path, _value, _device_id, _tenant), do: {:error, :invalid_event_path}

  defp handle_created(network_id, value, device_id, tenant) do
    network_deployment =
      Containers.fetch_network_deployment!(network_id, device_id, tenant: tenant)

    case value do
      true ->
        Containers.mark_network_deployment_as_available(network_deployment, tenant: tenant)

      false ->
        Containers.mark_network_deployment_as_unavailable(network_deployment, tenant: tenant)

      nil ->
        Containers.destroy_network_deployment!(network_deployment, tenant: tenant)
        {:ok, network_deployment}
    end
  end

  defp update_network_deployment(network_id, device_id, attrs, tenant) do
    case Containers.fetch_network_deployment(network_id, device_id, tenant: tenant) do
      {:ok, network_deployment} ->
        Containers.update_network_deployment(network_deployment, attrs, tenant: tenant)

      {:error, _reason} = error ->
        if attrs |> Map.values() |> Enum.all?(&is_nil/1), do: :ok, else: error
    end
  end

  defp parse_status("Received"), do: {:ok, :received}
  defp parse_status("Receive"), do: {:ok, :received}
  defp parse_status("Missing"), do: {:ok, :missing}
  defp parse_status("Present"), do: {:ok, :present}
  defp parse_status("Error"), do: {:ok, :error}
  defp parse_status(nil), do: {:ok, nil}
  defp parse_status(_), do: {:error, :unsupported_status}
end
