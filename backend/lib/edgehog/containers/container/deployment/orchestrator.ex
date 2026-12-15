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

defmodule Edgehog.Containers.Container.Deployment.Orchestrator do
  @moduledoc """
  Orchestrator for all the provisioner processes of a container.

  A container consists of various resources (image, volumes, networks, secrets,
  etc.), each managed by its own provisioner process.

  This orchestrator is responsible for:
  - Spawning independent resource provisioners
  - Waiting for prerequisites before spawning dependent provisioners
  - Emitting readiness when every resource finishes
  - Emitting failure if any resource fails to start or reports a failure
  """

  use GenServer, restart: :transient

  alias Edgehog.Containers.Container
  alias Edgehog.Containers.Container.Deployment.Orchestrator.Core
  alias Edgehog.Containers.Container.Deployment.Orchestrator.Registry, as: ContainerRegistry
  alias Edgehog.Containers.DeviceMapping
  alias Edgehog.Containers.DeviceRequest
  alias Edgehog.Containers.EnvFile
  alias Edgehog.Containers.FileBind
  alias Edgehog.Containers.Image
  alias Edgehog.Containers.Network
  alias Edgehog.Containers.NetworkOption
  alias Edgehog.Containers.Secret.Deployment, as: SecretDeployment
  alias Edgehog.Containers.SecretRef.Deployment, as: SecretRefDeployment
  alias Edgehog.Containers.Telemetry
  alias Edgehog.Containers.Volume

  @test Mix.env() == :test
  @sup Edgehog.Containers.Container.Deployment.Orchestrator.Supervisor

  # API

  @doc """
  Conducts the provisioning of a container deployment.

  Starts the orchestrator for `container_deployment` under
  `Edgehog.Containers.Container.Deployment.Orchestrator.Supervisor`. If an
  orchestrator for the same container deployment ID is already running, its `pid`
  is returned without starting a duplicate process.

  ## Options

  - `:mode` - `:auto` (default) to load and provision resources immediately on
    startup, or manual mode (used in tests alongside `start/1`).

  Returns `{:ok, pid}` or `{:error, reason}`.
  """
  def conduct(
        %Container.Deployment{id: id} = container_deployment,
        deployment,
        tenant,
        opts \\ []
      ) do
    args =
      opts
      |> Keyword.put(:container_deployment, container_deployment)
      |> Keyword.put(:deployment, deployment)
      |> Keyword.put(:tenant, tenant)

    child_spec = Supervisor.child_spec({__MODULE__, args}, id: id)

    with {:error, {:already_started, pid}} <- DynamicSupervisor.start_child(@sup, child_spec) do
      {:ok, pid}
    end
  end

  @doc """
  Starts the orchestrator `GenServer` linked to the current process and
  registered in `Edgehog.Containers.Container.Deployment.Orchestrator.Registry`.
  """
  def start_link(args) do
    container_deployment = Keyword.fetch!(args, :container_deployment)
    GenServer.start_link(__MODULE__, args, name: name(container_deployment))
  end

  @doc """
  Returns the PubSub topic onto which the orchestrator broadcasts terminal
  `:ready` and `:failure` events.

  Accepts either a `%Edgehog.Containers.Container.Deployment{}` struct or a
  non-empty string ID.
  """
  defdelegate topic(container_deployment_or_id), to: Core

  @doc """
  Returns the `:via` tuple used to register and look up the orchestrator process
  for a `%Edgehog.Containers.Container.Deployment{}` struct.
  """
  def name(%Container.Deployment{id: id}) do
    {:via, Registry, {ContainerRegistry, id}}
  end

  # In test environment, allow starting resource loading explicitly via a cast so
  # the test process can subscribe or monitor the orchestrator beforehand.
  if @test do
    @doc """
    Triggers resource loading and provisioning when the orchestrator was started
    outside `:auto` mode in tests.
    """
    def start(provisioner) do
      GenServer.cast(provisioner, :start)
    end

    @impl GenServer
    def handle_cast(:start, %{phase: :idle} = state) do
      {:noreply, state, {:continue, :load_resources}}
    end

    @impl GenServer
    def handle_cast(:start, state) do
      {:noreply, state}
    end
  end

  # Callbacks

  @impl GenServer
  def init(args) do
    container_deployment = Keyword.fetch!(args, :container_deployment)
    deployment = Keyword.fetch!(args, :deployment)
    tenant = Keyword.fetch!(args, :tenant)
    mode = Keyword.get(args, :mode, :auto)

    Core.put_logger_metadata(container_deployment, deployment)

    started_at =
      Telemetry.container_deployment_started(container_deployment, deployment, tenant: tenant)

    state =
      Core.new_state(
        container_deployment: container_deployment,
        deployment: deployment,
        tenant: tenant,
        mode: mode,
        started_at: started_at
      )

    {:ok, state, {:continue, :maybe_load_resources}}
  end

  ## Continues

  # Only auto-start resource loading when running in :auto mode; otherwise wait
  # for an explicit start/1 signal in tests.
  @impl GenServer
  def handle_continue(:maybe_load_resources, %{mode: :auto} = state) do
    {:noreply, state, {:continue, :load_resources}}
  end

  @impl GenServer
  def handle_continue(:maybe_load_resources, state) do
    {:noreply, state}
  end

  # Preloads all required container deployment associations into state.
  @impl GenServer
  def handle_continue(:load_resources, state) do
    Core.log_resources_loading(state.container_deployment.id)

    case Core.load_resources(state) do
      {:ok, new_state} ->
        {:noreply, new_state, {:continue, :provision_independent_deployments}}

      {:error, reason} ->
        Core.log_load_resources_failed(state.container_deployment.id, reason)
        fail_container(state)
    end
  end

  # Spawns provisioners that have no prerequisites, then checks whether
  # dependent provisioners or terminal states can immediately transition.
  @impl GenServer
  def handle_continue(:provision_independent_deployments, state) do
    state
    |> Core.provision_independent_deployments()
    |> evaluate_progress()
  end

  ## Infos

  @impl GenServer
  def handle_info({:ready, %Image.Deployment{}}, state) do
    state |> Core.image_ready() |> evaluate_progress()
  end

  @impl GenServer
  def handle_info({:ready, %Volume.Deployment{id: id}}, state) do
    state = Core.volume_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %Network.Deployment{id: id}}, state) do
    state = Core.network_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %SecretDeployment{id: id}}, state) do
    state = Core.secret_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %SecretRefDeployment{id: id}}, state) do
    state = Core.secret_ref_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %DeviceMapping.Deployment{id: id}}, state) do
    state = Core.device_mapping_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %DeviceRequest.Deployment{id: id}}, state) do
    state = Core.device_request_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %FileBind{id: id}}, state) do
    state = Core.file_bind_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %EnvFile{id: id}}, state) do
    state = Core.env_file_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %NetworkOption{id: id}}, state) do
    state = Core.network_option_ready(id, state)
    evaluate_progress(state)
  end

  @impl GenServer
  def handle_info({:ready, %Container.Deployment{}}, state) do
    state |> Core.container_ready() |> evaluate_progress()
  end

  @impl GenServer
  def handle_info({:failure, payload}, state) do
    Core.log_provisioner_failed(state.container_deployment.id, payload)
    fail_container(state)
  end

  ## State Machine Progression

  # Starts any dependent provisioners whose prerequisites are now satisfied, then
  # transitions to failure, completion, or continues waiting.
  defp evaluate_progress(state) do
    state = Core.maybe_provision_dependent_deployments(state)

    cond do
      Core.failed?(state) ->
        fail_container(state)

      Core.ready?(state) ->
        complete_container(state)

      true ->
        {:noreply, state}
    end
  end

  # Cleans up PubSub subscriptions, records completion telemetry, broadcasts
  # :ready, and stops normally.
  defp complete_container(state) do
    state =
      state
      |> Core.cleanup()
      |> Map.put(:phase, :completed)

    %{
      container_deployment: container_deployment,
      deployment: deployment,
      tenant: tenant,
      started_at: started_at
    } = state

    Telemetry.container_deployment_completed(
      container_deployment,
      deployment,
      [tenant: tenant],
      started_at
    )

    broadcast_terminal_event(container_deployment, :ready)

    {:stop, :normal, state}
  end

  # Cleans up PubSub subscriptions, records failure telemetry, broadcasts
  # :failure, and stops with {:shutdown, :container_failed}.
  defp fail_container(state) do
    state =
      state
      |> Core.cleanup()
      |> Map.put(:phase, :failed)

    %{
      container_deployment: container_deployment,
      deployment: deployment,
      tenant: tenant,
      started_at: started_at
    } = state

    Core.log_provisioning_failed(container_deployment.id)

    Telemetry.container_deployment_failed(
      container_deployment,
      deployment,
      [tenant: tenant],
      started_at
    )

    broadcast_terminal_event(container_deployment, :failure)

    {:stop, {:shutdown, :container_failed}, state}
  end

  defp broadcast_terminal_event(container_deployment, event_name) do
    topic = topic(container_deployment)

    event = %Phoenix.Socket.Broadcast{
      topic: topic,
      event: event_name,
      payload: container_deployment
    }

    case Phoenix.PubSub.broadcast(Edgehog.PubSub, topic, event) do
      :ok ->
        :ok

      {:error, reason} ->
        Core.log_broadcast_failed(container_deployment.id, event_name, reason)
    end
  end
end
