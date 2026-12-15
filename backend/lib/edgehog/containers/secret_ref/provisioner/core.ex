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

defmodule Edgehog.Containers.SecretRef.Deployment.Provisioner.Core do
  @moduledoc false
  use Edgehog.Provisioner.Core

  alias Edgehog.Astarte.Device.AvailableSecretRefs.SecretRefStatus
  alias Edgehog.Containers.SecretRef.Deployment.Provisioner.Audit
  alias Edgehog.Devices

  @impl Edgehog.Provisioner.Core.Behaviour
  def ready?(%{state: state}), do: state in [:received, :missing, :available]

  @impl Edgehog.Provisioner.Core.Behaviour
  def topic(%{id: id}), do: "ready:secret_ref_deployments:#{id}"
  def topic(id), do: "ready:secret_ref_deployments:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def subscribe_topic(%{id: id}), do: "secret_ref_deployments:#{id}"
  def subscribe_topic(id), do: "secret_ref_deployments:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def name(%{id: id}),
    do: {:via, Registry, {Edgehog.Containers.SecretRef.Deployment.Provisioner.Registry, id}}

  @impl Edgehog.Provisioner.Core.Behaviour
  def send_to_device(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)
    deployment = Keyword.fetch!(opts, :deployment)

    with {:ok, resource} <- Ash.load(resource, [:secret_ref, :device], tenant: tenant),
         {:ok, secret_ref} <- Map.fetch(resource, :secret_ref),
         {:ok, device} <- Map.fetch(resource, :device),
         {:ok, device} <-
           Devices.send_create_secret_ref_request(device, secret_ref, deployment, tenant: tenant) do
      Audit.sent_to_device(secret_ref, device, tenant)
    end
  end

  @impl Edgehog.Provisioner.Core.Behaviour
  def reconcile(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)

    with {:ok, resource} <-
           Ash.load(resource, [secret_ref: [], device: [:available_secret_refs]], tenant: tenant),
         {:ok, secret_ref} <- Map.fetch(resource, :secret_ref),
         {:ok, device} <- Map.fetch(resource, :device),
         {:ok, available_resources} <- Map.fetch(device, :available_secret_refs) do
      available_resources
      |> Enum.find(:not_found, &(&1.id == secret_ref.id))
      |> maybe_update(resource, tenant)
    end
  end

  defp maybe_update(%SecretRefStatus{status: status}, resource, tenant) do
    case status do
      :received -> mark(resource, :mark_as_received, tenant)
      :missing -> mark(resource, :mark_as_missing, tenant)
      :available -> mark(resource, :mark_as_available, tenant)
      :error -> mark(resource, :mark_as_errored, tenant)
      nil -> :not_found
    end
  end

  defp maybe_update(_other, _resource, _tenant), do: :not_found

  defp mark(resource, action, tenant) do
    resource
    |> Ash.Changeset.for_update(action)
    |> Ash.update(tenant: tenant)
  end
end
