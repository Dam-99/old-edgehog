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

defmodule Edgehog.OSManagement.EstimatedEgress do
  @moduledoc """
  Estimates OTA payload egress based on payload size and status transitions.

  For the OTAEvent interface, egress is recorded when deployment completes.
  For the legacy OTAResponse interface, egress is recorded when the
  operation succeeds.

  Operations with unknown payload sizes are skipped.

  This is an approximation of bucket egress and does not account for
  partial downloads or transfers that fail before the completion event.
  Concurrent or out-of-order events may result in duplicate measurements.
  """

  alias Edgehog.OSManagement.OTAOperation
  alias Edgehog.OSManagement.Telemetry

  def record(
        %OTAOperation{status: previous_status},
        %OTAOperation{status: status, payload_size_bytes: bytes},
        completion_status,
        tenant
      )
      when is_integer(bytes) and bytes >= 0 and
             previous_status != completion_status and
             status == completion_status do
    Telemetry.ota_payload_transferred(tenant, bytes)
  end

  def record(_previous_operation, _updated_operation, _completion_status, _tenant),
    do: :ok
end
