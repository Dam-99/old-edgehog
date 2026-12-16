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

defimpl Edgehog.Campaigns.CampaignMechanism.Core,
  for: Edgehog.Campaigns.CampaignMechanism.ImagePolicyUpdate do
  use Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore,
    mechanism_type: :image_policy_update,
    capability: :image_policies,
    status_handler: Edgehog.Triggers.IncomingData.Handlers.AvailableImagePolicies,
    event_handler: Edgehog.Triggers.IncomingData.Handlers.ImagePolicyEvent,
    load_spec: [image_policy_update: [image_policy: [:public_key]]]

  alias Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore
  alias Edgehog.Devices

  @impl PropertyCore
  def resource_key(mechanism), do: mechanism.image_policy.registry_id

  @impl PropertyCore
  def dispatch(mechanism, device, tenant_id) do
    Devices.update_image_policy(device, mechanism.image_policy, tenant: tenant_id)
  end
end
