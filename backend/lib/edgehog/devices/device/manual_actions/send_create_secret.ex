#
# This file is part of Edgehog.
#
# Copyright 2024 - 2026 SECO Mind Srl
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

defmodule Edgehog.Devices.Device.ManualActions.SendCreateSecret do
  @moduledoc false

  use Ash.Resource.ManualUpdate

  alias Edgehog.Astarte.Device.CreateSecretRequest
  alias Edgehog.Astarte.Device.CreateSecretRequest.RequestData

  @impl Ash.Resource.ManualUpdate
  def update(changeset, _opts, %{tenant: tenant} = _context) do
    device = changeset.data

    with {:ok, deployment} <- Ash.Changeset.fetch_argument(changeset, :deployment),
         {:ok, secret} <- Ash.Changeset.fetch_argument(changeset, :secret),
         {:ok, device} <- Ash.load(device, :appengine_client),
         {:ok, secret} <- Ash.load(secret, :content, tenant: tenant),
         data = %RequestData{
           id: secret.id,
           deploymentId: deployment.id,
           content: Base.encode64(secret.content)
         },
         :ok <-
           CreateSecretRequest.send_create_secret_request(
             device.appengine_client,
             device.device_id,
             data
           ) do
      {:ok, device}
    end
  end
end
