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

defmodule Edgehog.Containers.Secret.Deployment do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource],
    notifiers: [Ash.Notifier.PubSub]

  alias Edgehog.Containers.Release.Deployment
  alias Edgehog.Containers.Secret
  alias Edgehog.Containers.Secret.Deployment.Changes
  alias Edgehog.Devices.Device

  graphql do
    type :secret_deployment

    subscriptions do
      pubsub EdgehogWeb.Endpoint

      subscribe :secret_deployments_by_device do
        action_types [:create, :update, :destroy]
        read_action :read_by_device
        relay_id_translations device_id: :device
      end
    end
  end

  actions do
    defaults [:read, :destroy, create: [:secret_id, :device_id, :state]]

    create :deploy do
      description """
      Deploys an image on a device, the status according to device triggers.
      """

      argument :secret, :struct do
        constraints instance_of: Secret
        allow_nil? false
      end

      argument :device, :struct do
        constraints instance_of: Device
        allow_nil? false
      end

      change manage_relationship(:secret, type: :append)
      change manage_relationship(:device, type: :append)
    end

    update :send_deployment do
      description """
      Sends the deployment to the device.
      Deploys the necessary resources and sends the deployment request.
      """

      argument :deployment, :struct do
        constraints instance_of: Deployment
        allow_nil? false
      end

      require_atomic? false

      change Changes.DeploySecretOnDevice
    end

    update :mark_as_created do
      change set_attribute(:state, :created)
    end

    update :mark_as_received do
      change set_attribute(:state, :received)
    end

    update :mark_as_missing do
      change set_attribute(:state, :missing)
    end

    update :mark_as_errored do
      change set_attribute(:state, :error)
    end

    update :set_state do
      accept [:state]
    end

    read :read_by_device do
      argument :device_id, :id, allow_nil?: false

      get_by :device_id
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :state, :atom,
      constraints: [
        one_of: [:created, :received, :missing, :error]
      ],
      public?: true

    timestamps()
  end

  relationships do
    belongs_to :secret, Secret do
      attribute_type :uuid
      public? true
    end

    belongs_to :device, Device
  end

  calculations do
    calculate :is_ready, :boolean, expr(state in [:received, :missing, :created]) do
      public? true
    end
  end

  identities do
    identity :secret_instance, [:secret_id, :device_id]
  end

  pub_sub do
    prefix "secret_deployments"
    module EdgehogWeb.Endpoint

    publish :mark_as_errored, [[:id, "*"]]
    publish :mark_as_created, [[:id, "*"]]
    publish :mark_as_received, [[:id, "*"]]
    publish :mark_as_missing, [[:id, "*"]]
    publish :set_state, [[:id, "*"]]
  end

  postgres do
    table "secret_deployments"

    references do
      reference :device, on_delete: :delete
      reference :secret, on_delete: :delete
    end
  end
end
