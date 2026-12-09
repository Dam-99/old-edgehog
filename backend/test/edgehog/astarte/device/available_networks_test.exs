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

defmodule Edgehog.Astarte.Device.AvailableNetworksTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures
  import Tesla.Mock

  alias Astarte.Client.AppEngine
  alias Edgehog.Astarte.Device.AvailableNetworks
  alias Edgehog.Astarte.Device.AvailableNetworks.NetworkStatus

  setup do
    tenant = tenant_fixture()
    cluster = cluster_fixture()
    realm = realm_fixture(cluster_id: cluster.id, tenant: tenant)
    device = device_fixture(realm_id: realm.id, tenant: tenant)

    {:ok, appengine_client} =
      AppEngine.new(cluster.base_api_url, realm.name, private_key: realm.private_key)

    {:ok, device: device, appengine_client: appengine_client}
  end

  test "get/2 correctly parses available networks with v0.2 and v0.1 properties", %{
    device: device,
    appengine_client: appengine_client
  } do
    response = %{
      "data" => %{
        "network-1" => %{
          "created" => true,
          "status" => "Present",
          "statusIpam" => %{
            "subnets" => %{
              "key" => ["172.18.0.0/16", "172.19.0.0/16"],
              "ipsInUse" => ["2", "5"],
              "dynamicIpsAvailable" => [65_532, 65_529]
            }
          },
          "ipam" => %{
            "config" => %{
              "subnets" => ["172.18.0.0/16", "172.19.0.0/16"],
              "ipRanges" => ["172.18.1.0/24", "172.19.1.0/24"],
              "gateways" => ["172.18.0.1", "172.19.0.1"]
            }
          }
        },
        "network-2" => %{
          "created" => false
        }
      }
    }

    mock(fn
      %{method: :get, url: _api_url} ->
        json(response)
    end)

    assert {:ok, networks} = AvailableNetworks.get(appengine_client, device.device_id)

    assert Enum.sort_by(networks, & &1.id) == [
             %NetworkStatus{
               id: "network-1",
               created: true,
               status: :present,
               status_ipam_subnets: ["172.18.0.0/16", "172.19.0.0/16"],
               status_ipam_ips_in_use: [2, 5],
               status_ipam_dynamic_ips_available: [65_532, 65_529],
               ipam_config_subnets: ["172.18.0.0/16", "172.19.0.0/16"],
               ipam_config_ip_ranges: ["172.18.1.0/24", "172.19.1.0/24"],
               ipam_config_gateways: ["172.18.0.1", "172.19.0.1"]
             },
             %NetworkStatus{
               id: "network-2",
               created: false
             }
           ]
  end

  test "parse_network_status/1 parses all documented status values" do
    for {raw_status, expected_status} <- [
          {"Received", :received},
          {"Receive", :received},
          {"Missing", :missing},
          {"Present", :present},
          {"Error", :error},
          {nil, nil}
        ] do
      assert %NetworkStatus{id: "network-1", status: ^expected_status} =
               AvailableNetworks.parse_network_status(
                 {"network-1",
                  %{
                    "created" => true,
                    "status" => raw_status
                  }}
               )
    end
  end
end
