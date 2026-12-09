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

  alias Edgehog.Containers.PublicKey.Changes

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
        actions [:create, :update, :destroy]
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
      upsert_fields [:label, :pem]
      upsert_condition expr(is_nil(pem))

      change Changes.ComputeFingerprint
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
      accept [:label]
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

    timestamps()
  end

  relationships do
    has_many :image_policies, Edgehog.Containers.ImagePolicy do
      public? true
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
