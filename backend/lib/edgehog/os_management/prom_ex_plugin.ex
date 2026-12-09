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

defmodule Edgehog.OSManagement.PromExPlugin do
  @moduledoc """
  PromEx plugin for OS management metrics.
  """

  use PromEx.Plugin

  alias Edgehog.OSManagement.Telemetry

  @impl PromEx.Plugin
  def event_metrics(_opts) do
    [
      Event.build(
        :os_management_ota_payload_transfer_event_metrics,
        [
          sum(
            [:edgehog, :os_management, :ota_payload, :estimated_egress, :bytes, :total],
            event_name: Telemetry.ota_payload_transfer_event(),
            measurement: :bytes,
            tags: [:tenant_slug],
            description: "Total estimated OTA payload egress in bytes per tenant."
          )
        ]
      )
    ]
  end
end
