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

defmodule Edgehog.Containers.Container.Deployment.Orchestrator.Core do
  @moduledoc """
  Container orchestrator state transitions, subscription lifecycle, and
  resource provisioning helpers.
  """

  alias Edgehog.Containers.Container
  alias Edgehog.Containers.Container.Deployment.Provisioner, as: ContainerProvisioner
  alias Edgehog.Containers.DeviceMapping
  alias Edgehog.Containers.DeviceRequest
  alias Edgehog.Containers.EnvFile.Provisioner, as: EnvFileProvisioner
  alias Edgehog.Containers.FileBind.Provisioner, as: FileBindProvisioner
  alias Edgehog.Containers.Image
  alias Edgehog.Containers.Network
  alias Edgehog.Containers.NetworkOption.Provisioner, as: NetworkOptionProvisioner
  alias Edgehog.Containers.Secret.Deployment.Provisioner, as: SecretDeploymentProvisioner

  alias Edgehog.Containers.SecretRef.Deployment.Provisioner,
    as: SecretRefDeploymentProvisioner

  alias Edgehog.Containers.Volume

  require Logger

  @collection_mappings [
    {:volume_deployments, :volumes_to_provision, :volume_provisioning},
    {:network_deployments, :networks_to_provision, :network_provisioning},
    {:secret_deployments, :secrets_to_provision, :secret_provisioning},
    {:secret_ref_deployments, :secret_refs_to_provision, :secret_ref_provisioning},
    {:device_mapping_deployments, :device_mappings_to_provision, :device_mapping_provisioning},
    {:device_request_deployments, :device_requests_to_provision, :device_request_provisioning},
    {:file_binds, :file_binds_to_provision, :file_bind_provisioning},
    {:env_files, :env_files_to_provision, :env_file_provisioning},
    {:network_options, :network_options_to_provision, :network_option_provisioning}
  ]

  @pending_keys Enum.map(@collection_mappings, &elem(&1, 1))

  @to_load [
    :image_deployment,
    :network_deployments,
    :secret_deployments,
    :secret_ref_deployments,
    :volume_deployments,
    :device_mapping_deployments,
    :device_request_deployments,
    :file_binds,
    :env_files,
    :network_options
  ]

  @doc """
  Returns the readiness PubSub topic for a `%Edgehog.Containers.Container.Deployment{}`
  struct or non-empty string ID.
  """
  def topic(%Container.Deployment{id: id}),
    do: "container_deployments:ready:#{id}"

  def topic(id) when is_binary(id) and id != "",
    do: "container_deployments:ready:#{id}"

  @doc """
  Builds the initial state for the orchestrator `GenServer`.
  """
  def new_state(opts) do
    mode = Keyword.get(opts, :mode, :auto)

    %{
      container_deployment: Keyword.fetch!(opts, :container_deployment),
      deployment: Keyword.fetch!(opts, :deployment),
      tenant: Keyword.fetch!(opts, :tenant),
      mode: mode,
      child_mode: Keyword.get(opts, :child_mode, mode),
      started_at: Keyword.fetch!(opts, :started_at),
      phase: :idle,
      provisioning_failed: false,
      independent_provisioning_started: false,
      secret_refs_provisioning_started: false,
      network_options_provisioning_started: false,
      subscribed_topics: MapSet.new()
    }
  end

  @doc """
  Attaches `container_deployment_id` and `deployment_id` to the current process's
  `Logger` metadata.
  """
  def put_logger_metadata(container_deployment, deployment) do
    Logger.metadata(
      container_deployment_id: Map.get(container_deployment, :id),
      deployment_id: Map.get(deployment, :id)
    )
  end

  @doc """
  Loads the necessary resources and initializes tracking keys in the state.

  `state.container_deployment` is kept unloaded so terminal PubSub broadcasts and
  Telemetry payloads do not leak loaded secret or env-file associations.
  """
  def load_resources(state) do
    %{
      container_deployment: container_deployment,
      tenant: tenant
    } = state

    state = Map.put(state, :phase, :loading)

    with {:ok, loaded} <- Ash.load(container_deployment, @to_load, tenant: tenant),
         {:ok, collections} <- fetch_collections(loaded) do
      # Bang: if there is no image deployment it's a massive error, we should
      # crash
      %Image.Deployment{} = image_deployment = Map.fetch!(loaded, :image_deployment)

      empty_pending = Map.new(@pending_keys, &{&1, MapSet.new()})

      initial_statuses =
        Map.new(@collection_mappings, fn {_source, _pending, status_key} ->
          {status_key, :pending}
        end)

      new_state =
        state
        |> Map.merge(collections)
        |> Map.merge(empty_pending)
        |> Map.merge(initial_statuses)
        |> Map.put(:image_deployment, image_deployment)
        |> Map.put(:image_provisioning, :pending)
        |> Map.put(:container_provisioning, :pending)
        |> Map.put(:provisioning_failed, false)
        |> Map.put(:independent_provisioning_started, false)
        |> Map.put(:secret_refs_provisioning_started, false)
        |> Map.put(:network_options_provisioning_started, false)

      {:ok, new_state}
    end
  end

  @doc """
  Returns `true` if any provisioner failed to start.
  """
  def failed?(state), do: Map.get(state, :provisioning_failed, false) == true

  # Dependent readiness & triggers

  @doc """
  Spawns dependent provisioners (`secret_ref_deployments` and `network_options`)
  once their prerequisite resources have finished provisioning.
  """
  def maybe_provision_dependent_deployments(state) do
    state =
      if ready_to_provision_secret_refs?(state) do
        provision_secret_ref_deployments(state)
      else
        state
      end

    if ready_to_provision_network_options?(state) do
      provision_network_option_deployments(state)
    else
      state
    end
  end

  @doc """
  Returns `true` when secret references can be provisioned (after independent
  provisioning has started, the container is ready, and all secrets are ready).
  """
  def ready_to_provision_secret_refs?(%{provisioning_failed: true}), do: false
  def ready_to_provision_secret_refs?(%{secret_refs_provisioning_started: true}), do: false
  def ready_to_provision_secret_refs?(%{independent_provisioning_started: false}), do: false

  def ready_to_provision_secret_refs?(state) do
    container_ready? = Map.get(state, :container_provisioning) == :completed

    secrets_ready? =
      state
      |> Map.get(:secrets_to_provision, [])
      |> Enum.empty?()

    container_ready? and secrets_ready?
  end

  @doc """
  Returns `true` when network options can be provisioned (after independent
  provisioning has started, the container is ready, and all networks are ready).
  """
  def ready_to_provision_network_options?(%{provisioning_failed: true}), do: false

  def ready_to_provision_network_options?(%{network_options_provisioning_started: true}),
    do: false

  def ready_to_provision_network_options?(%{independent_provisioning_started: false}), do: false

  def ready_to_provision_network_options?(state) do
    container_ready? = Map.get(state, :container_provisioning) == :completed

    networks_ready? =
      state
      |> Map.get(:networks_to_provision, [])
      |> Enum.empty?()

    container_ready? and networks_ready?
  end

  @doc """
  Returns `true` when all independent and dependent resources have finished
  provisioning without failure.
  """
  def ready?(%{provisioning_failed: true}), do: false
  def ready?(%{secret_refs_provisioning_started: false}), do: false
  def ready?(%{network_options_provisioning_started: false}), do: false

  def ready?(state) do
    provisioning_completed? =
      Map.get(state, :image_provisioning) == :completed and
        Map.get(state, :container_provisioning) == :completed

    no_pending_resources? =
      Enum.all?(@pending_keys, fn key ->
        state
        |> Map.get(key, [])
        |> Enum.empty?()
      end)

    provisioning_completed? and no_pending_resources?
  end

  # Readiness transitions

  @doc """
  Marks image provisioning as `:completed`.
  """
  def image_ready(state) do
    Map.put(state, :image_provisioning, :completed)
  end

  @doc """
  Marks container provisioning as `:completed`.
  """
  def container_ready(state) do
    Map.put(state, :container_provisioning, :completed)
  end

  @doc """
  Marks the given volume deployment ID as provisioned.
  """
  def volume_ready(id, state) do
    remove_pending(state, :volumes_to_provision, :volume_provisioning, id)
  end

  @doc """
  Marks the given network deployment ID as provisioned.
  """
  def network_ready(id, state) do
    remove_pending(state, :networks_to_provision, :network_provisioning, id)
  end

  @doc """
  Marks the given secret deployment ID as provisioned.
  """
  def secret_ready(id, state) do
    remove_pending(state, :secrets_to_provision, :secret_provisioning, id)
  end

  @doc """
  Marks the given secret reference deployment ID as provisioned.
  """
  def secret_ref_ready(id, state) do
    remove_pending(state, :secret_refs_to_provision, :secret_ref_provisioning, id)
  end

  @doc """
  Marks the given device mapping deployment ID as provisioned.
  """
  def device_mapping_ready(id, state) do
    remove_pending(state, :device_mappings_to_provision, :device_mapping_provisioning, id)
  end

  @doc """
  Marks the given device request deployment ID as provisioned.
  """
  def device_request_ready(id, state) do
    remove_pending(state, :device_requests_to_provision, :device_request_provisioning, id)
  end

  @doc """
  Marks the given file bind ID as provisioned.
  """
  def file_bind_ready(id, state) do
    remove_pending(state, :file_binds_to_provision, :file_bind_provisioning, id)
  end

  @doc """
  Marks the given env file ID as provisioned.
  """
  def env_file_ready(id, state) do
    remove_pending(state, :env_files_to_provision, :env_file_provisioning, id)
  end

  @doc """
  Marks the given network option ID as provisioned.
  """
  def network_option_ready(id, state) do
    remove_pending(state, :network_options_to_provision, :network_option_provisioning, id)
  end

  defp remove_pending(state, pending_key, status_key, id) do
    updated_pending = delete_pending_id(Map.get(state, pending_key, MapSet.new()), id)
    state = Map.put(state, pending_key, updated_pending)

    if Enum.empty?(updated_pending) and Map.has_key?(state, status_key) do
      Map.put(state, status_key, :completed)
    else
      state
    end
  end

  defp delete_pending_id(%MapSet{} = set, id), do: MapSet.delete(set, id)

  defp delete_pending_id(list, id) when is_list(list) do
    Enum.reject(list, fn
      %{id: item_id} -> item_id == id
      item_id -> item_id == id
    end)
  end

  # Provisioning orchestration

  @doc """
  Starts provisioners for all independent container resources, halting early if
  any provisioner fails to start.
  """
  def provision_independent_deployments(%{independent_provisioning_started: true} = state),
    do: state

  def provision_independent_deployments(state) do
    state =
      state
      |> Map.put(:phase, :provisioning_independent)
      |> Map.put(:independent_provisioning_started, true)

    steps = [
      &provision_image/1,
      &provision_volumes/1,
      &provision_networks/1,
      &provision_secrets/1,
      &provision_device_mappings/1,
      &provision_device_requests/1,
      &provision_file_binds/1,
      &provision_env_files/1,
      &provision_container/1
    ]

    run_provisioning_steps(state, steps)
  end

  @doc """
  Starts provisioners for all secret reference deployments.
  """
  def provision_secret_ref_deployments(%{secret_refs_provisioning_started: true} = state),
    do: state

  def provision_secret_ref_deployments(state) do
    state
    |> Map.put(:secret_refs_provisioning_started, true)
    |> provision_secret_refs()
  end

  @doc """
  Starts provisioners for all network option deployments.
  """
  def provision_network_option_deployments(%{network_options_provisioning_started: true} = state),
    do: state

  def provision_network_option_deployments(state) do
    state
    |> Map.put(:phase, :provisioning_dependent)
    |> Map.put(:network_options_provisioning_started, true)
    |> provision_network_options()
  end

  defp run_provisioning_steps(state, steps) do
    Enum.reduce_while(steps, state, fn step, acc ->
      next_state = step.(acc)

      if failed?(next_state) do
        {:halt, next_state}
      else
        {:cont, next_state}
      end
    end)
  end

  @doc """
  Unsubscribes from all active PubSub topics tracked by the orchestrator.
  """
  def cleanup(state) do
    state
    |> Map.get(:subscribed_topics, MapSet.new())
    |> Enum.each(&Phoenix.PubSub.unsubscribe(Edgehog.PubSub, &1))

    Map.put(state, :subscribed_topics, MapSet.new())
  end

  # Individual & Collection Provisioners

  defp provision_image(%{image_provisioning: status} = state)
       when status in [:started, :completed],
       do: state

  defp provision_image(state) do
    provision_single(
      state,
      state.image_deployment,
      "image",
      &Image.Deployment.Provisioner.Core.topic/1,
      &Image.Deployment.Provisioner.provision/3,
      :image_provisioning
    )
  end

  defp provision_container(%{container_provisioning: status} = state)
       when status in [:started, :completed],
       do: state

  defp provision_container(state) do
    provision_single(
      state,
      state.container_deployment,
      "container",
      &ContainerProvisioner.Core.topic/1,
      &ContainerProvisioner.provision/3,
      :container_provisioning
    )
  end

  defp provision_volumes(state) do
    provision_collection(
      state,
      :volume_deployments,
      :volumes_to_provision,
      "volume",
      &Volume.Deployment.Provisioner.Core.topic/1,
      &Volume.Deployment.Provisioner.provision/3,
      :volume_provisioning
    )
  end

  defp provision_networks(state) do
    provision_collection(
      state,
      :network_deployments,
      :networks_to_provision,
      "network",
      &Network.Deployment.Provisioner.Core.topic/1,
      &Network.Deployment.Provisioner.provision/3,
      :network_provisioning
    )
  end

  defp provision_secrets(state) do
    provision_collection(
      state,
      :secret_deployments,
      :secrets_to_provision,
      "secret",
      &SecretDeploymentProvisioner.Core.topic/1,
      &SecretDeploymentProvisioner.provision/3,
      :secret_provisioning
    )
  end

  defp provision_secret_refs(state) do
    provision_collection(
      state,
      :secret_ref_deployments,
      :secret_refs_to_provision,
      "secret reference",
      &SecretRefDeploymentProvisioner.Core.topic/1,
      &SecretRefDeploymentProvisioner.provision/3,
      :secret_ref_provisioning
    )
  end

  defp provision_device_mappings(state) do
    provision_collection(
      state,
      :device_mapping_deployments,
      :device_mappings_to_provision,
      "device_mapping",
      &DeviceMapping.Deployment.Provisioner.Core.topic/1,
      &DeviceMapping.Deployment.Provisioner.provision/3,
      :device_mapping_provisioning
    )
  end

  defp provision_device_requests(state) do
    provision_collection(
      state,
      :device_request_deployments,
      :device_requests_to_provision,
      "device_request",
      &DeviceRequest.Deployment.Provisioner.Core.topic/1,
      &DeviceRequest.Deployment.Provisioner.provision/3,
      :device_request_provisioning
    )
  end

  defp provision_file_binds(state) do
    provision_collection(
      state,
      :file_binds,
      :file_binds_to_provision,
      "file_bind",
      &FileBindProvisioner.Core.topic/1,
      &FileBindProvisioner.provision/3,
      :file_bind_provisioning
    )
  end

  defp provision_env_files(state) do
    provision_collection(
      state,
      :env_files,
      :env_files_to_provision,
      "env_file",
      &EnvFileProvisioner.Core.topic/1,
      &EnvFileProvisioner.provision/3,
      :env_file_provisioning
    )
  end

  defp provision_network_options(state) do
    provision_collection(
      state,
      :network_options,
      :network_options_to_provision,
      "network_option",
      &NetworkOptionProvisioner.Core.topic/1,
      &NetworkOptionProvisioner.provision/3,
      :network_option_provisioning
    )
  end

  # Generic Provisioning Engines

  defp provision_single(state, resource, label, topic_fn, provision_fn, status_key) do
    case start_provisioner(state, resource, label, topic_fn, provision_fn) do
      {:ok, new_state} ->
        Map.put(new_state, status_key, :started)

      {:error, failed_state} ->
        Map.put(failed_state, status_key, :failed)
    end
  end

  defp provision_collection(
         state,
         source_key,
         pending_key,
         label,
         topic_fn,
         provision_fn,
         status_key
       ) do
    items = Map.get(state, source_key, [])
    base_state = Map.put(state, pending_key, MapSet.new())

    result_state =
      Enum.reduce_while(items, base_state, fn item, acc ->
        case start_provisioner(acc, item, label, topic_fn, provision_fn) do
          {:ok, next_acc} ->
            {:cont, Map.update!(next_acc, pending_key, &MapSet.put(&1, item.id))}

          {:error, failed_state} ->
            {:halt, Map.put(failed_state, status_key, :failed)}
        end
      end)

    if failed?(result_state) do
      result_state
    else
      status = if items == [], do: :completed, else: :started
      Map.put(result_state, status_key, status)
    end
  end

  defp start_provisioner(state, resource, label, topic_fn, provision_fn) do
    topic = topic_fn.(resource)

    already_subscribed? =
      state
      |> Map.get(:subscribed_topics, MapSet.new())
      |> MapSet.member?(topic)

    case subscribe_once(state, topic) do
      {:ok, subscribed_state} ->
        do_start_provisioner(
          subscribed_state,
          resource,
          label,
          topic,
          already_subscribed?,
          provision_fn
        )

      {:error, reason} ->
        log_provisioner_start_failed(label, resource.id, {:pubsub_subscribe_failed, reason})
        {:error, Map.put(state, :provisioning_failed, true)}
    end
  end

  defp do_start_provisioner(state, resource, label, topic, already_subscribed?, provision_fn) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    mode = Map.get(state, :child_mode, Map.get(state, :mode, :auto))

    case provision_fn.(resource, tenant, deployment: deployment, mode: mode) do
      {:ok, _pid} ->
        {:ok, state}

      {:error, reason} ->
        failed_state =
          if already_subscribed?, do: state, else: unsubscribe_topic(state, topic)

        log_provisioner_start_failed(label, resource.id, reason)
        {:error, Map.put(failed_state, :provisioning_failed, true)}
    end
  end

  # Internal State Helpers

  defp fetch_collections(loaded) do
    Enum.reduce_while(@collection_mappings, {:ok, %{}}, fn {source_key, _pending, _status},
                                                           {:ok, acc} ->
      case Map.get(loaded, source_key) do
        list when is_list(list) ->
          {:cont, {:ok, Map.put(acc, source_key, list)}}

        nil ->
          {:cont, {:ok, Map.put(acc, source_key, [])}}

        %Ash.NotLoaded{} ->
          {:halt, {:error, {:association_not_loaded, source_key}}}

        other ->
          {:halt, {:error, {:invalid_association, source_key, other}}}
      end
    end)
  end

  defp subscribe_once(state, topic) do
    subscribed = Map.get(state, :subscribed_topics, MapSet.new())

    if MapSet.member?(subscribed, topic) do
      {:ok, state}
    else
      case Phoenix.PubSub.subscribe(Edgehog.PubSub, topic) do
        :ok ->
          {:ok, Map.put(state, :subscribed_topics, MapSet.put(subscribed, topic))}

        {:error, _reason} = error ->
          error
      end
    end
  end

  defp unsubscribe_topic(state, topic) do
    Phoenix.PubSub.unsubscribe(Edgehog.PubSub, topic)
    Map.update(state, :subscribed_topics, MapSet.new(), &MapSet.delete(&1, topic))
  end

  # Logging functions

  def log_resources_loading(container_deployment_id) do
    Logger.debug("Loading resources for container deployment #{container_deployment_id}")
  end

  def log_load_resources_failed(container_deployment_id, reason) do
    Logger.error("""
    Error while loading the resources for container deployment #{container_deployment_id}: #{inspect(reason)}.

    The container deployment will be marked as failed.
    """)
  end

  def log_provisioner_failed(container_deployment_id) do
    Logger.warning(
      "A provisioner for container deployment #{container_deployment_id} gave up. Failing the container deployment."
    )
  end

  def log_provisioner_failed(container_deployment_id, %{__struct__: mod, id: id}) do
    Logger.warning(
      "Provisioner #{inspect(mod)} (#{id}) for container deployment #{container_deployment_id} reported failure. Failing the container deployment."
    )
  end

  def log_provisioner_failed(container_deployment_id, _payload) do
    log_provisioner_failed(container_deployment_id)
  end

  def log_provisioning_failed(container_deployment_id) do
    Logger.warning("Container deployment #{container_deployment_id} provisioning failed.")
  end

  def log_provisioner_start_failed(resource_type, resource_id, reason) do
    Logger.warning(
      "Error while starting #{resource_type} #{resource_id} provisioner: #{inspect(reason)}"
    )
  end

  def log_broadcast_failed(container_deployment_id, event_name, reason) do
    Logger.error(
      "Failed to broadcast #{inspect(event_name)} for container deployment #{container_deployment_id}: #{inspect(reason)}"
    )
  end
end
