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

defmodule Edgehog.Containers.ImagePolicy do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource]

  alias Edgehog.Containers.Changes.StartPropertyCampaign
  alias Edgehog.Containers.ImagePolicy.Changes
  alias Edgehog.Containers.ImagePolicy.Types
  alias Edgehog.Containers.ImagePolicy.Validations
  alias Edgehog.Containers.PublicKey
  alias Edgehog.Containers.Validations.NoActiveCampaign

  resource do
    description """
    Defines a container image verification policy for a target registry or
    repository scope (either rejecting matching images or requiring them to be
    signed by a specific public key).
    """
  end

  graphql do
    type :image_policy

    subscriptions do
      pubsub EdgehogWeb.Endpoint

      subscribe :image_policy do
        actions [:create, :update, :delete, :destroy]
      end
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:repository, :type]

      argument :public_key_id, :uuid

      change Changes.SetRegistryID

      change manage_relationship(:public_key_id, :public_key, type: :append),
        where: [present(:public_key_id)]

      change set_attribute(:user_defined, true)
      change Changes.ValidatePublicKeyNotInDeletion, only_when_valid?: true
      change {StartPropertyCampaign, mechanism: :image_policy_add}
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:type]

      argument :public_key_id, :uuid

      validate attribute_equals(:in_deletion, false),
        message: "cannot update an image policy that is in deletion"

      validate NoActiveCampaign

      change set_attribute(:public_key_id, nil),
        where: [attribute_equals(:type, :reject)]

      change manage_relationship(:public_key_id, :public_key, type: :append_and_remove),
        where: [present(:public_key_id)]

      change Changes.ValidatePublicKeyNotInDeletion, only_when_valid?: true
      change {StartPropertyCampaign, mechanism: :image_policy_update}
    end

    update :delete do
      description "Marks the image policy as in deletion and starts a fleet-wide unset campaign."
      accept []
      require_atomic? false

      validate NoActiveCampaign

      change set_attribute(:in_deletion, true)

      change {StartPropertyCampaign, mechanism: :image_policy_unset, destroy_if_finished?: true}
    end

    read :user_defined do
      description "Lists active user-defined image policies."
      filter expr(user_defined and not in_deletion)
    end
  end

  validations do
    validate {Validations.RepositoryScope, []} do
      where [present(:repository)]
    end

    validate present(:public_key_id) do
      where [attribute_equals(:type, :signed_by)]
      message "must be present when policy type is signed_by"
    end

    validate absent(:public_key_id) do
      where [attribute_equals(:type, :reject)]
      message "must not be set when policy type is reject"
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :repository, :string do
      description "The container registry or repository scope to which this policy applies."
      allow_nil? false
      public? true
    end

    attribute :registry_id, :string do
      description "The deterministic thumbprint derived from the repository scope used on devices."
      allow_nil? false
      writable? false
      public? true
    end

    attribute :type, Types.PolicyType do
      description "The verification policy requirement applied to images matching this repository."
      allow_nil? false
      public? true
    end

    attribute :in_deletion, :boolean do
      description "Whether this image policy is currently being removed from devices by an unset campaign."
      allow_nil? false
      default false
      writable? false
      public? true
    end

    attribute :user_defined, :boolean do
      description "Whether this image policy was created by a user rather than reported by a device."
      default false
    end

    timestamps()
  end

  relationships do
    belongs_to :public_key, PublicKey do
      description "The trusted public key used when policy type is signed_by."
      attribute_type :uuid
      attribute_public? false
      allow_nil? true
      public? true
    end

    has_many :campaigns, Edgehog.Campaigns.Campaign do
      source_attribute :tenant_id
      destination_attribute :tenant_id

      filter expr(
               campaign_mechanism[:type] in [
                 :image_policy_add,
                 :image_policy_update,
                 :image_policy_unset
               ] and
                 fragment(
                   "?->>'image_policy_id' = ?",
                   campaign_mechanism,
                   type(parent(id), :string)
                 )
             )
    end
  end

  calculations do
    # Ash.Query.Aggregate.default_value(:exists) returns nil, causing AshGraphql
    # to expose public :exists aggregates as nullable `Boolean`. Wrapping the
    # aggregate in an expression calculation preserves non-null `Boolean!`.
    calculate :has_active_campaign, :boolean, expr(active_campaign_exists) do
      description "Whether an active campaign currently targets this image policy."
      allow_nil? false
      public? true
    end
  end

  aggregates do
    exists :active_campaign_exists, :campaigns do
      description "Whether an active campaign currently targets this image policy."
      public? false
      filter expr(status in [:scheduled, :idle, :in_progress, :pausing, :paused])
    end

    first :public_key_in_deletion, :public_key, :in_deletion do
      description "Whether the referenced public key is marked for deletion."
      public? false
    end
  end

  identities do
    identity :unique_repository, [:repository]
    identity :unique_registry_id, [:registry_id]
  end

  postgres do
    table "image_policies"

    references do
      reference :public_key, on_delete: :nothing, match_with: [tenant_id: :tenant_id]
    end
  end
end
