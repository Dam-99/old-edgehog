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

defmodule Edgehog.Containers.FileBind.Update do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Containers,
    extensions: [AshGraphql.Resource],
    notifiers: [Ash.Notifier.PubSub]

  alias Edgehog.Containers.FileBind.Storage, as: FileBindStorage
  alias Edgehog.Containers.FileBind.Update.Changes
  alias Edgehog.Containers.FileBind.Update.Status

  graphql do
    type :file_bind_update

    subscriptions do
      pubsub EdgehogWeb.Endpoint

      subscribe :file_bind_updates_by_file_bind do
        action_types [:create, :update]
        read_action :read_by_file_bind
        relay_id_translations file_bind_id: :file_bind
      end
    end
  end

  actions do
    defaults [:read, :destroy]

    read :read_by_file_bind do
      argument :file_bind_id, :uuid_v7, allow_nil?: false

      filter expr(file_bind_id == ^arg(:file_bind_id))
    end

    create :create do
      primary? true

      accept [
        :file_bind_id,
        :file_download_request_id,
        :file_move_request_id,
        :status,
        :storage_key
      ]

      argument :file_move_request, :map

      change manage_relationship(:file_move_request, on_no_match: {:create, :create_pending})
      change set_context(%{warn_on_transaction_hooks?: false})
    end

    update :mark_as_moving do
      require_atomic? false

      validate data_one_of(:status, [:downloading])

      change set_attribute(:status, :moving), only_when_valid?: true
    end

    update :complete do
      require_atomic? false

      validate data_one_of(:status, [:downloading, :moving])

      change set_attribute(:status, :completed), only_when_valid?: true
      change Changes.CompleteUpdate, only_when_valid?: true
    end

    update :fail do
      require_atomic? false

      accept [:error_message]

      validate data_one_of(:status, [:downloading, :moving])

      change set_attribute(:status, :failed), only_when_valid?: true

      change after_transaction(fn
               changeset, {:ok, update} = result, _context ->
                 _ =
                   changeset.to_tenant
                   |> FileBindStorage.file_path(update.file_bind_id, update.storage_key)
                   |> FileBindStorage.delete()

                 result

               _changeset, result, _context ->
                 result
             end),
             only_when_valid?: true,
             where: [attribute_does_not_equal(:storage_key, nil)]
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :status, Status do
      description "The current status of the in-place file bind update."
      allow_nil? false
      default :downloading
      public? true
    end

    attribute :error_message, :string do
      description "Error message describing why the file bind update failed, if any."
      public? true
    end

    attribute :storage_key, :uuid_v7

    timestamps do
      public? true
    end
  end

  relationships do
    belongs_to :file_bind, Edgehog.Containers.FileBind do
      attribute_type :uuid_v7
      allow_nil? false
      public? true
    end

    belongs_to :file_download_request, Edgehog.Files.FileDownloadRequest do
      attribute_type :uuid_v7
      allow_nil? true
    end

    belongs_to :file_move_request, Edgehog.Files.FileMoveRequest do
      attribute_type :uuid_v7
      allow_nil? true
    end
  end

  aggregates do
    first :file_name, :file_download_request, :file_name do
      description "Name of the replacement file being applied."
      public? true
    end
  end

  identities do
    identity :active_update_per_file_bind, [:file_bind_id] do
      where expr(status in [:downloading, :moving])
      message "an update is already in progress for this file bind"
    end
  end

  pub_sub do
    prefix "file_bind_updates"
    module EdgehogWeb.Endpoint

    publish :create, [[:file_bind_id, "*"]]
    publish :mark_as_moving, [[:file_bind_id, "*"]]
    publish :complete, [[:file_bind_id, "*"]]
    publish :fail, [[:file_bind_id, "*"]]
  end

  postgres do
    table "container_deployment_file_bind_updates"

    identity_index_names active_update_per_file_bind: "file_bind_updates_active_unique_idx"
    identity_wheres_to_sql active_update_per_file_bind: "status IN ('downloading', 'moving')"

    references do
      reference :file_bind,
        name: "file_bind_updates_file_bind_id_fkey",
        on_delete: :delete

      reference :file_download_request,
        name: "file_bind_updates_file_download_request_id_fkey",
        on_delete: :nilify

      reference :file_move_request,
        name: "file_bind_updates_file_move_request_id_fkey",
        on_delete: :nilify
    end
  end
end
