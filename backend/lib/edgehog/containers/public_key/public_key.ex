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

defmodule Edgehog.Containers.PublicKey do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource]

  alias Edgehog.Containers.Changes.StartPropertyCampaign
  alias Edgehog.Containers.PublicKey.Changes
  alias Edgehog.Containers.PublicKey.Validations
  alias Edgehog.Containers.Validations.NoActiveCampaign

  resource do
    description """
    A trusted X.509 certificate used by devices to verify container image
    signatures, uniquely identified on devices by its derived fingerprint.
    """
  end

  graphql do
    type :public_key

    subscriptions do
      pubsub EdgehogWeb.Endpoint

      subscribe :public_key do
        actions [:create, :update, :delete, :destroy]
      end
    end

    paginate_relationship_with image_policies: :relay
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:label, :pem]
      require_attributes [:pem]

      upsert? true
      upsert_identity :unique_fingerprint
      upsert_fields [:label, :pem, :user_defined]
      upsert_condition expr(not user_defined and not in_deletion)

      change set_attribute(:user_defined, true)
      change Changes.ComputeFingerprint
      change {StartPropertyCampaign, mechanism: :public_key_add}
    end

    create :from_device do
      description "Idempotently registers a public key reported by a device."
      accept [:fingerprint]

      upsert? true
      upsert_identity :unique_fingerprint
      upsert_fields []
      return_skipped_upsert? true
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:label]

      validate attribute_equals(:in_deletion, false),
        message: "cannot update a public key that is in deletion"

      validate NoActiveCampaign
    end

    update :delete do
      description "Marks the public key as in deletion and starts a fleet-wide unset campaign."
      accept []
      require_atomic? false

      validate NoActiveCampaign
      validate Validations.NoReferencingImagePolicies

      change set_attribute(:in_deletion, true)

      change {StartPropertyCampaign, mechanism: :public_key_unset, destroy_if_finished?: true}
    end

    read :user_defined do
      description "Lists active user-defined public keys."
      filter expr(user_defined and not in_deletion)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :label, :string do
      description "A human-readable label identifying this public key."
      public? true
    end

    attribute :pem, :string do
      description "The PEM-encoded X.509 certificate."
      public? true
    end

    attribute :fingerprint, :string do
      description "The certificate fingerprint used to identify this key on devices."
      allow_nil? false
      public? true
    end

    attribute :in_deletion, :boolean do
      description "Whether this public key is currently being removed from devices by an unset campaign."
      allow_nil? false
      default false
      writable? false
      public? true
    end

    attribute :user_defined, :boolean do
      description "Whether this public key was created by a user rather than reported by a device."
      default false
    end

    timestamps()
  end

  relationships do
    has_many :image_policies, Edgehog.Containers.ImagePolicy do
      public? true
    end

    has_many :campaigns, Edgehog.Campaigns.Campaign do
      source_attribute :tenant_id
      destination_attribute :tenant_id

      filter expr(
               campaign_mechanism[:type] in [:public_key_add, :public_key_unset] and
                 fragment(
                   "?->>'public_key_id' = ?",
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
      description "Whether an active campaign currently targets this public key."
      allow_nil? false
      public? true
    end
  end

  aggregates do
    exists :active_campaign_exists, :campaigns do
      description "Whether an active campaign currently targets this public key."
      public? false
      filter expr(status in [:scheduled, :idle, :in_progress, :pausing, :paused])
    end

    exists :has_image_policies, :image_policies do
      description "Whether any image policy references this public key."
      public? false
    end
  end

  identities do
    identity :unique_fingerprint, [:fingerprint]
    identity :unique_label, [:label]
  end

  postgres do
    table "public_keys"
  end
end
