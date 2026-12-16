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
  for: Edgehog.Campaigns.CampaignMechanism.PublicKeyUnset do
  use Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore,
    mechanism_type: :public_key_unset,
    capability: :public_keys,
    status_handler: Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeys,
    event_handler: Edgehog.Triggers.IncomingData.Handlers.PublicKeyEvent,
    load_spec: [public_key_unset: [:public_key]],
    destroy_in_deletion: :public_key

  alias Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore
  alias Edgehog.Devices

  @impl PropertyCore
  def resource_key(mechanism), do: mechanism.public_key.fingerprint

  @impl PropertyCore
  def dispatch(mechanism, device, tenant_id) do
    Devices.unset_public_key(device, mechanism.public_key.fingerprint, tenant: tenant_id)
  end
end
