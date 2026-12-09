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

defmodule Edgehog.Containers.Secret do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource]

  alias Edgehog.Containers.Secret.Calculations
  alias Edgehog.Containers.Secret.Changes

  graphql do
    type :secret
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      description "Creates a new secret."
      accept [:name]

      argument :content, :string do
        allow_nil? false
        sensitive? true
      end

      change Changes.EncryptContent
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
    end

    attribute :encrypted_content, :binary do
      allow_nil? false
      sensitive? true
    end

    attribute :dek, :string do
      allow_nil? false
      sensitive? true
    end

    create_timestamp :inserted_at do
      description "The creation timestamp of the secret"
      public? true
    end

    update_timestamp :updated_at do
      description "The timestamp of the last update to the secret"
      public? true
    end
  end

  calculations do
    calculate :content, :string, Calculations.DecryptContent do
      public? false
      sensitive? true
    end

    calculate :hash,
              :string,
              {Edgehog.Containers.Calculations.Hash, fields: [:name, :content]} do
      allow_nil? false
      public? true
    end
  end

  postgres do
    table "secrets"
    repo Edgehog.Repo
  end
end
