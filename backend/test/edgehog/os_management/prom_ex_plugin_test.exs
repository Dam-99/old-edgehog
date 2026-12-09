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

defmodule Edgehog.OSManagement.PromExPluginTest do
  use Edgehog.DataCase, async: false

  import Edgehog.TenantsFixtures

  alias Edgehog.OSManagement.PromExPlugin
  alias Edgehog.OSManagement.Telemetry

  test "tracks estimated OTA payload egress bytes per tenant" do
    tenant_a = tenant_fixture()
    tenant_b = tenant_fixture()

    [metrics] = PromExPlugin.event_metrics([])

    assert PromExPlugin in Edgehog.PromEx.plugins()

    start_supervised!(
      {TelemetryMetricsPrometheus.Core,
       name: :os_management_metrics_test,
       metrics: metrics.metrics,
       require_seconds: false,
       start_async: false}
    )

    Telemetry.ota_payload_transferred(tenant_a, 500)
    Telemetry.ota_payload_transferred(tenant_a, 800)
    Telemetry.ota_payload_transferred(tenant_b, 300)

    lines =
      :os_management_metrics_test
      |> TelemetryMetricsPrometheus.Core.scrape()
      |> String.split("\n")

    assert ~s(edgehog_os_management_ota_payload_estimated_egress_bytes_total{tenant_slug="#{tenant_a.slug}"} 1300) in lines

    assert ~s(edgehog_os_management_ota_payload_estimated_egress_bytes_total{tenant_slug="#{tenant_b.slug}"} 300) in lines
  end
end
