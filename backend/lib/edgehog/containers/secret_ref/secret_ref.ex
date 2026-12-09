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

defmodule Edgehog.Containers.SecretRef do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource]

  graphql do
    type :secret_ref
  end

  actions do
    defaults [
      :read,
      :destroy,
      create: [:target, :uid, :gid, :mode, :container_id, :secret_id],
      update: [:target, :uid, :gid, :mode]
    ]
  end

  attributes do
    uuid_primary_key :id

    attribute :target, :string do
      public? true
    end

    attribute :uid, :integer do
      public? true
    end

    attribute :gid, :integer do
      public? true
    end

    attribute :mode, :integer do
      public? true
    end
  end

  relationships do
    belongs_to :container, Edgehog.Containers.Container do
      public? true
      allow_nil? false
      attribute_type :uuid
    end

    belongs_to :secret, Edgehog.Containers.Secret do
      public? true
      allow_nil? false
      attribute_type :uuid
    end
  end

  calculations do
    calculate :hash,
              :string,
              {Edgehog.Containers.Calculations.Hash,
               fields: [:target, :uid, :gid, :mode], relationships: [:secret]} do
      allow_nil? false
    end
  end

  identities do
    identity :unique_container_secret, [:container_id, :secret_id]
  end

  postgres do
    table "secret_refs"
    repo Edgehog.Repo

    references do
      reference :container, on_delete: :delete
    end
  end
end
