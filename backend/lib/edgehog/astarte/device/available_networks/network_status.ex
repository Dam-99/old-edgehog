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

defmodule Edgehog.Astarte.Device.AvailableNetworks.NetworkStatus do
  @moduledoc false
  @enforce_keys [:id, :created]
  defstruct [
    :id,
    :created,
    :status,
    :status_ipam_subnets,
    :status_ipam_ips_in_use,
    :status_ipam_dynamic_ips_available,
    :ipam_config_subnets,
    :ipam_config_ip_ranges,
    :ipam_config_gateways
  ]

  @type t() :: %__MODULE__{
          id: String.t(),
          created: boolean() | nil,
          status: :received | :missing | :present | :error | nil,
          status_ipam_subnets: list(String.t()) | nil,
          status_ipam_ips_in_use: list(integer()) | nil,
          status_ipam_dynamic_ips_available: list(integer()) | nil,
          ipam_config_subnets: list(String.t()) | nil,
          ipam_config_ip_ranges: list(String.t()) | nil,
          ipam_config_gateways: list(String.t()) | nil
        }
end
