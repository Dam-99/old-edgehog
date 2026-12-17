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

defmodule Edgehog.Files.FileMoveRequest.Provisioner.Core do
  @moduledoc false
  use Edgehog.Provisioner.Core

  alias Edgehog.Files

  @impl Edgehog.Provisioner.Core.Behaviour
  def ready?(%{status: status}), do: status in [:completed, :failed]

  @impl Edgehog.Provisioner.Core.Behaviour
  def topic(%{id: id}), do: "ready:file_move_requests:#{id}"
  def topic(id), do: "ready:file_move_requests:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def subscribe_topic(%{id: id}), do: "file_move_requests:#{id}"
  def subscribe_topic(id), do: "file_move_requests:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def name(%{id: id}),
    do: {:via, Registry, {Edgehog.Files.FileMoveRequest.Provisioner.Registry, id}}

  @impl Edgehog.Provisioner.Core.Behaviour
  def send_to_device(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)

    Files.send_file_move_request(resource, tenant: tenant)
  end

  @impl Edgehog.Provisioner.Core.Behaviour
  def reconcile(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)

    case Files.fetch_file_move_request(resource.id, tenant: tenant) do
      {:ok, %{status: :pending}} -> :not_found
      {:ok, file_move_request} -> {:ok, file_move_request}
      {:error, _} -> :not_found
    end
  end
end
