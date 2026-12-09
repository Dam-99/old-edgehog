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

defmodule Edgehog.Containers.Types.NetworkOption do
  @moduledoc """
  Input type to represent network options for a container on a network.
  """

  use AshGraphql.Type

  use Ash.Type.NewType,
    subtype_of: :map,
    constraints: [
      fields: [
        network_id: [
          type: :uuid,
          allow_nil?: false
        ],
        ipv4_address: [
          type: :string
        ],
        ipv6_address: [
          type: :string
        ],
        link_local_ips: [
          type: {:array, :string}
        ],
        links: [
          type: {:array, :string}
        ],
        mac_address: [
          type: :string
        ],
        aliases: [
          type: {:array, :string}
        ],
        driver_opt_keys: [
          type: {:array, :string}
        ],
        driver_opt_values: [
          type: {:array, :string}
        ],
        gw_priority: [
          type: :integer
        ],
        gateway: [
          type: :string
        ],
        ip_address: [
          type: :string
        ],
        ip_prefix_len: [
          type: :integer
        ],
        ipv6_gateway: [
          type: :string
        ],
        global_ipv6_address: [
          type: :string
        ],
        global_ipv6_prefix_len: [
          type: :integer
        ],
        dns_names: [
          type: {:array, :string}
        ]
      ]
    ]

  @impl AshGraphql.Type
  def graphql_input_type(_), do: :network_option_spec_input

  @impl AshGraphql.Type
  def graphql_type(_), do: :network_option_spec
end
