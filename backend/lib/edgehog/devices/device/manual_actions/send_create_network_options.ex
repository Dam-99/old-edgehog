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

defmodule Edgehog.Devices.Device.ManualActions.SendCreateNetworkOptions do
  @moduledoc false

  use Ash.Resource.ManualUpdate

  alias Edgehog.Astarte.Device.CreateNetworkOptionsRequest
  alias Edgehog.Astarte.Device.CreateNetworkOptionsRequest.RequestData

  @impl Ash.Resource.ManualUpdate
  def update(changeset, _opts, _context) do
    device = changeset.data

    with {:ok, deployment} <- Ash.Changeset.fetch_argument(changeset, :deployment),
         {:ok, network_option} <- Ash.Changeset.fetch_argument(changeset, :network_option),
         {:ok, network_option} <- Ash.load(network_option, :container_deployment),
         {:ok, device} <- Ash.load(device, :appengine_client) do
      data = %RequestData{
        id: network_option.id,
        deploymentId: deployment.id,
        containerId: network_option.container_deployment.container_id,
        networkId: network_option.network_id,
        ipv4Address: network_option.ipv4_address,
        ipv6Address: network_option.ipv6_address,
        linkLocalIps: network_option.link_local_ips,
        links: network_option.links,
        macAddress: network_option.mac_address,
        aliases: network_option.aliases,
        driverOptKeys: network_option.driver_opt_keys,
        driverOptValues: network_option.driver_opt_values,
        gwPriority: network_option.gw_priority,
        gateway: network_option.gateway,
        ipAddress: network_option.ip_address,
        ipPrefixLen: network_option.ip_prefix_len,
        ipv6Gateway: network_option.ipv6_gateway,
        globalIpv6Address: network_option.global_ipv6_address,
        globalIpv6PrefixLen: network_option.global_ipv6_prefix_len,
        dnsNames: network_option.dns_names
      }

      with :ok <-
             CreateNetworkOptionsRequest.send_create_network_options_request(
               device.appengine_client,
               device.device_id,
               data
             ) do
        {:ok, device}
      end
    end
  end
end
