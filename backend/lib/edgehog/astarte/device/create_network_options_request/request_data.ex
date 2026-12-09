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

defmodule Edgehog.Astarte.Device.CreateNetworkOptionsRequest.RequestData do
  @moduledoc false

  @enforce_keys [:id, :deploymentId, :containerId, :networkId]
  defstruct [
    :id,
    :deploymentId,
    :containerId,
    :networkId,
    :ipv4Address,
    :ipv6Address,
    :linkLocalIps,
    :links,
    :macAddress,
    :aliases,
    :driverOptKeys,
    :driverOptValues,
    :gwPriority,
    :gateway,
    :ipAddress,
    :ipPrefixLen,
    :ipv6Gateway,
    :globalIpv6Address,
    :globalIpv6PrefixLen,
    :dnsNames
  ]

  @type t() :: %__MODULE__{
          id: String.t(),
          deploymentId: String.t(),
          containerId: String.t(),
          networkId: String.t(),
          ipv4Address: String.t() | nil,
          ipv6Address: String.t() | nil,
          linkLocalIps: [String.t()] | nil,
          links: [String.t()] | nil,
          macAddress: String.t() | nil,
          aliases: [String.t()] | nil,
          driverOptKeys: [String.t()] | nil,
          driverOptValues: [String.t()] | nil,
          gwPriority: integer() | nil,
          gateway: String.t() | nil,
          ipAddress: String.t() | nil,
          ipPrefixLen: integer() | nil,
          ipv6Gateway: String.t() | nil,
          globalIpv6Address: String.t() | nil,
          globalIpv6PrefixLen: integer() | nil,
          dnsNames: [String.t()] | nil
        }
end
