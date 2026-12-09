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

defmodule Edgehog.OSManagement.Telemetry do
  @moduledoc """
  Emits telemetry events for OS management.

  Events can be emitted on the following topics:

  - `[:edgehog, :os_management, :ota_payload, :transferred]` when OTA payload
    transfer bytes are recorded. Measurements contain `bytes`.
    Metadata contains `tenant_slug`.
  """
  @ota_payload_transfer [:edgehog, :os_management, :ota_payload, :transferred]

  def ota_payload_transfer_event, do: @ota_payload_transfer

  def ota_payload_transferred(tenant, bytes) when is_integer(bytes) and bytes >= 0 do
    :telemetry.execute(@ota_payload_transfer, %{bytes: bytes}, %{tenant_slug: tenant.slug})
  end
end
