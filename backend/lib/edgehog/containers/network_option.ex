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

defmodule Edgehog.Containers.NetworkOption do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource],
    notifiers: [Ash.Notifier.PubSub]

  alias Edgehog.Containers.Container.Deployment
  alias Edgehog.Containers.Network
  alias Edgehog.Devices.Device

  audit_log do
    action_types [:update]
    actions [:create, :destroy]
  end

  graphql do
    type :network_option
  end

  actions do
    defaults [:read]

    create :create do
      primary? true

      accept [
        :container_deployment_id,
        :device_id,
        :network_id,
        :ipv4_address,
        :ipv6_address,
        :link_local_ips,
        :links,
        :mac_address,
        :aliases,
        :driver_opt_keys,
        :driver_opt_values,
        :gw_priority,
        :gateway,
        :ip_address,
        :ip_prefix_len,
        :ipv6_gateway,
        :global_ipv6_address,
        :global_ipv6_prefix_len,
        :dns_names
      ]
    end

    create :create_fixture do
      accept [
        :container_deployment_id,
        :device_id,
        :network_id,
        :ipv4_address,
        :ipv6_address,
        :link_local_ips,
        :links,
        :mac_address,
        :aliases,
        :driver_opt_keys,
        :driver_opt_values,
        :gw_priority,
        :gateway,
        :ip_address,
        :ip_prefix_len,
        :ipv6_gateway,
        :global_ipv6_address,
        :global_ipv6_prefix_len,
        :dns_names,
        :state,
        :last_message
      ]
    end

    update :mark_as_sent do
      require_atomic? false
      change set_attribute(:state, :sent)
    end

    update :mark_as_available do
      require_atomic? false
      change set_attribute(:state, :available)
    end

    update :mark_as_unavailable do
      require_atomic? false
      change set_attribute(:state, :unavailable)
    end

    update :mark_as_errored do
      require_atomic? false

      argument :message, :string do
        allow_nil? false
      end

      change set_attribute(:last_message, arg(:message))
      change set_attribute(:state, :error)
    end

    update :set_state do
      require_atomic? false
      accept [:state]
    end

    destroy :destroy do
      require_atomic? false
    end

    destroy :destroy_fixture do
      require_atomic? false
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :ipv4_address, :string do
      description "IPv4 address for the endpoint's IPAM configuration."
      public? true
    end

    attribute :ipv6_address, :string do
      description "IPv6 address for the endpoint's IPAM configuration."
      public? true
    end

    attribute :link_local_ips, {:array, :string} do
      description "List of link-local IP addresses for the endpoint's IPAM configuration."
      public? true
    end

    attribute :links, {:array, :string} do
      description "List of links for the endpoint."
      public? true
    end

    attribute :mac_address, :string do
      description "MAC address for the endpoint on this network."
      public? true
    end

    attribute :aliases, {:array, :string} do
      description "List of network aliases for the endpoint."
      public? true
    end

    attribute :driver_opt_keys, {:array, :string} do
      description "Keys for the mapping of driver options and values."
      public? true
    end

    attribute :driver_opt_values, {:array, :string} do
      description "Values for the mapping of driver options and keys."
      public? true
    end

    attribute :gw_priority, :integer do
      description "Determines which endpoint will provide the default gateway for a container."
      public? true
    end

    attribute :gateway, :string do
      description "Gateway address for this network."
      public? true
    end

    attribute :ip_address, :string do
      description "IPv4 address."
      public? true
    end

    attribute :ip_prefix_len, :integer do
      description "Mask length of the IPv4 address."
      public? true
    end

    attribute :ipv6_gateway, :string do
      description "IPv6 gateway address."
      public? true
    end

    attribute :global_ipv6_address, :string do
      description "Global IPv6 address."
      public? true
    end

    attribute :global_ipv6_prefix_len, :integer do
      description "Mask length of the global IPv6 address."
      public? true
    end

    attribute :dns_names, {:array, :string} do
      description "List of DNS names for the endpoint."
      public? true
    end

    attribute :state, :atom do
      description "The provisioning state of the network options on the device."
      public? true

      constraints one_of: [:created, :sent, :available, :unavailable, :error]
      allow_nil? false
      default :created
    end

    attribute :last_message, :string do
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :container_deployment, Deployment do
      attribute_type :uuid
      allow_nil? false
    end

    belongs_to :device, Device do
      allow_nil? false
    end

    belongs_to :network, Network do
      attribute_type :uuid
      allow_nil? false
    end
  end

  calculations do
    calculate :is_ready, :boolean, expr(state in [:available, :unavailable]) do
      public? true
    end
  end

  identities do
    identity :network_option_instance, [:container_deployment_id, :network_id]
  end

  pub_sub do
    prefix "network_options"
    module EdgehogWeb.Endpoint

    publish :mark_as_sent, [[:id, "*"]]
    publish :mark_as_available, [[:id, "*"]]
    publish :mark_as_unavailable, [[:id, "*"]]
    publish :mark_as_errored, [[:id, "*"]]
    publish :set_state, [[:id, "*"]]
  end

  postgres do
    table "container_deployment_network_options"
    repo Edgehog.Repo

    identity_index_names network_option_instance: "cd_network_options_instance_index"

    references do
      reference :container_deployment, on_delete: :delete
      reference :device, on_delete: :delete
      reference :network, on_delete: :delete
    end
  end
end
