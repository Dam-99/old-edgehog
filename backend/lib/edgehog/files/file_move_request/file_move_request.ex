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

defmodule Edgehog.Files.FileMoveRequest do
  @moduledoc false
  use Edgehog.MultitenantResource,
    domain: Edgehog.Files,
    notifiers: [Ash.Notifier.PubSub],
    audit?: false

  alias Edgehog.Files.FileMoveRequest.Changes
  alias Edgehog.Files.FileMoveRequest.ManualActions
  alias Edgehog.Files.FileMoveRequest.Status

  actions do
    defaults [:read, :destroy]

    create :create_pending do
      accept [:source_file_id, :destination_file_id, :force, :source_file_download_request_id]

      argument :device_id, :id do
        allow_nil? false
      end

      change manage_relationship(:device_id, :device,
               type: :append,
               eager_validate_with: Edgehog.Devices
             ),
             only_when_valid?: true
    end

    create :create_fixture do
      accept [
        :source_file_id,
        :destination_file_id,
        :force,
        :status,
        :response_code,
        :response_messages,
        :device_id,
        :source_file_download_request_id
      ]
    end

    action :send_file_move_request do
      argument :file_move_request, :struct do
        constraints instance_of: __MODULE__
        allow_nil? false
      end

      run ManualActions.SendFileMoveRequest
    end

    update :set_status do
      accept [:status]
    end

    update :set_response do
      require_atomic? false

      accept [:status, :response_code, :response_messages]

      validate data_one_of(:status, [:pending, :sent])

      change cascade_update(:source_device_file,
               action: :set_deleted,
               return_notifications?: true
             ),
             only_when_valid?: true,
             where: [attribute_equals(:status, :completed)]

      change Changes.HandleMoveResponse, only_when_valid?: true
    end

    update :mark_as_failed do
      require_atomic? false

      accept [:response_messages]

      validate data_one_of(:status, [:pending, :sent])

      change set_attribute(:status, :failed), only_when_valid?: true
      change Changes.HandleMoveResponse, only_when_valid?: true
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :source_file_id, :string do
      allow_nil? false
    end

    attribute :destination_file_id, :string do
      allow_nil? false
    end

    attribute :force, :boolean do
      allow_nil? false
      default false
    end

    attribute :status, Status do
      allow_nil? false
      default :pending
    end

    attribute :response_code, :integer

    attribute :response_messages, {:array, :string}

    timestamps()
  end

  relationships do
    belongs_to :device, Edgehog.Devices.Device do
      allow_nil? false
    end

    has_one :source_device_file, Edgehog.Files.DeviceFile do
      source_attribute :source_file_id
      destination_attribute :file_id
      filter expr(not deleted)
    end

    belongs_to :source_file_download_request, Edgehog.Files.FileDownloadRequest do
      attribute_type :uuid_v7
      allow_nil? true
    end

    has_one :file_bind_update, Edgehog.Containers.FileBind.Update do
      destination_attribute :file_move_request_id
    end
  end

  pub_sub do
    prefix "file_move_requests"
    module EdgehogWeb.Endpoint

    publish :set_response, [[:id, "*"]]
    publish :mark_as_failed, [[:id, "*"]]
  end

  postgres do
    table "file_move_requests"

    references do
      reference :device, on_delete: :delete

      reference :source_file_download_request,
        name: "file_move_requests_source_file_download_request_id_fkey",
        on_delete: :nilify
    end
  end
end
