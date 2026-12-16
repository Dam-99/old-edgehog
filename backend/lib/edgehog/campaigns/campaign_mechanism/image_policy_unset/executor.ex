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

defmodule Edgehog.Campaigns.CampaignMechanism.ImagePolicyUnset.Executor do
  @moduledoc """
  Executor for image policy unset campaigns using `LazyBatch`.
  """
  use Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyExecutor

  alias Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyExecutor

  @impl PropertyExecutor
  def classify_event(
        {:image_policy_status_updated, %{device_id: device_id, status: status} = payload}
      )
      when status in [:unset, :missing],
      do: {:operation_success, device_id, payload}

  def classify_event({:image_policy_event, %{device_id: device_id, status: :removed} = payload}),
    do: {:operation_success, device_id, payload}

  def classify_event(
        {:image_policy_status_updated, %{device_id: device_id, status: :error} = payload}
      ),
      do: {:operation_failure_event, device_id, payload}

  def classify_event({:image_policy_event, %{device_id: device_id, status: :error} = payload}),
    do: {:operation_failure_event, device_id, payload}

  def classify_event(_message), do: :ignore
end
