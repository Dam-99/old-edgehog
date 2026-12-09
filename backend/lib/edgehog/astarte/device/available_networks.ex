#
# This file is part of Edgehog.
#
# Copyright 2024 - 2026 SECO Mind Srl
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

defmodule Edgehog.Astarte.Device.AvailableNetworks do
  @moduledoc false

  @behaviour Edgehog.Astarte.Device.AvailableNetworks.Behaviour

  alias Astarte.Client.AppEngine
  alias Edgehog.Astarte.Device.AvailableNetworks.NetworkStatus

  @interface "io.edgehog.devicemanager.apps.AvailableNetworks"

  @impl Edgehog.Astarte.Device.AvailableNetworks.Behaviour
  def get(%AppEngine{} = client, device_id) do
    with {:ok, %{"data" => data}} <-
           AppEngine.Devices.get_properties_data(client, device_id, @interface) do
      {:ok, parse_data(data)}
    end
  end

  def parse_data(data), do: Enum.map(data, &parse_network_status/1)

  def parse_network_status({network_id, properties_data}) do
    %NetworkStatus{
      id: network_id,
      created: properties_data["created"],
      status: parse_status(properties_data["status"]),
      status_ipam_subnets: get_in(properties_data, ["statusIpam", "subnets", "key"]),
      status_ipam_ips_in_use:
        properties_data
        |> get_in(["statusIpam", "subnets", "ipsInUse"])
        |> parse_longinteger_array(),
      status_ipam_dynamic_ips_available:
        properties_data
        |> get_in(["statusIpam", "subnets", "dynamicIpsAvailable"])
        |> parse_longinteger_array(),
      ipam_config_subnets: get_in(properties_data, ["ipam", "config", "subnets"]),
      ipam_config_ip_ranges: get_in(properties_data, ["ipam", "config", "ipRanges"]),
      ipam_config_gateways: get_in(properties_data, ["ipam", "config", "gateways"])
    }
  end

  defp parse_longinteger_array(nil), do: nil

  defp parse_longinteger_array(values) when is_list(values),
    do: Enum.map(values, &parse_longinteger/1)

  defp parse_longinteger(nil), do: nil
  defp parse_longinteger(value) when is_integer(value), do: value

  defp parse_longinteger(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} -> integer
      _ -> nil
    end
  end

  defp parse_status("Received"), do: :received
  defp parse_status("Receive"), do: :received
  defp parse_status("Missing"), do: :missing
  defp parse_status("Present"), do: :present
  defp parse_status("Error"), do: :error
  defp parse_status(nil), do: nil
end
