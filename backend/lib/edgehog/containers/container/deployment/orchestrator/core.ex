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
  Container orchestrator pure functions.
  """

  alias Edgehog.Containers.Container.Deployment.Provisioner, as: ContainerProvisioner
  alias Edgehog.Containers.DeviceMapping
  alias Edgehog.Containers.DeviceRequest
  alias Edgehog.Containers.EnvFile
  alias Edgehog.Containers.EnvFile.Provisioner, as: EnvFileProvisioner
  alias Edgehog.Containers.FileBind
  alias Edgehog.Containers.FileBind.Provisioner, as: FileBindProvisioner
  alias Edgehog.Containers.Image
  alias Edgehog.Containers.Network
  alias Edgehog.Containers.NetworkOption
  alias Edgehog.Containers.NetworkOption.Provisioner, as: NetworkOptionProvisioner
  alias Edgehog.Containers.Secret.Deployment.Provisioner, as: SecretDeploymentProvisioner

  alias Edgehog.Containers.SecretRef.Deployment.Provisioner,
    as: SecretRefDeploymentProvisioner

  alias Edgehog.Containers.Volume

  require Logger

  @doc """
  Loads the necessary resources and puts them in the state.

  Returns the state with all the resources loaded in their respective keys.
  """
  def load_resources(state) do
    %{
      container_deployment: container_deployment,
      tenant: tenant
    } = state

    to_load = [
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

    with {:ok, container_deployment} <- Ash.load(container_deployment, to_load, tenant: tenant) do
      # Bang: if there is no image deployment it's a massive error, we should
      # crash
      image_deployment = Map.fetch!(container_deployment, :image_deployment)

      network_deployments = Map.get(container_deployment, :network_deployments, [])
      secret_deployments = Map.get(container_deployment, :secret_deployments, [])
      secret_ref_deployments = Map.get(container_deployment, :secret_ref_deployments, [])
      volume_deployments = Map.get(container_deployment, :volume_deployments, [])
      device_mapping_deployments = Map.get(container_deployment, :device_mapping_deployments, [])
      device_request_deployments = Map.get(container_deployment, :device_request_deployments, [])
      file_binds = Map.get(container_deployment, :file_binds, [])
      env_files = Map.get(container_deployment, :env_files, [])
      network_options = Map.get(container_deployment, :network_options, [])

      {:ok,
       state
       |> Map.put(:container_deployment, container_deployment)
       |> Map.put(:image_deployment, image_deployment)
       |> Map.put(:network_deployments, network_deployments)
       |> Map.put(:secret_deployments, secret_deployments)
       |> Map.put(:secret_ref_deployments, secret_ref_deployments)
       |> Map.put(:volume_deployments, volume_deployments)
       |> Map.put(:device_mapping_deployments, device_mapping_deployments)
       |> Map.put(:device_request_deployments, device_request_deployments)
       |> Map.put(:file_binds, file_binds)
       |> Map.put(:env_files, env_files)
       |> Map.put(:network_options, network_options)}
    end
  end

  def ready?(state) do
    provisioning_completed? =
      Enum.all?([:image_provisioning, :container_provisioning], fn key ->
        Map.fetch!(state, key) == :completed
      end)

    no_pending_resources? =
      Enum.all?(
        [
          :volumes_to_provision,
          :networks_to_provision,
          :secrets_to_provision,
          :secret_refs_to_provision,
          :device_mappings_to_provision,
          :device_requests_to_provision,
          :file_binds_to_provision,
          :env_files_to_provision,
          :network_options_to_provision
        ],
        fn key -> state |> Map.fetch!(key) |> Enum.empty?() end
      )

    provisioning_completed? and no_pending_resources?
  end

  @doc """
  Sets image provisioning to :completed

  Example:
  (%{image_provisioning: :started}) -> %{image_provisioning: :completed}
  """
  def image_ready(state) do
    %{
      state
      | image_provisioning: :completed
    }
  end

  @doc """
  Sets container provisioning to :completed

  Example:
  (%{container_provisioning: :started}) -> %{container_provisioning: :completed}
  """
  def container_ready(state) do
    %{
      state
      | container_provisioning: :completed
    }
  end

  @doc """
  Removes a volume from the list of volumes that need to be provisioned.

  The list of volumes to be provisioned is expected to be a list of volume
  deployments in the key `:volumes_to_provision` into the state.

  Example:
  if id matches depl2

  (id, %{volumes_to_provision: [depl1, depl2, depl3, ...]}) -> %{volumes_to_provision: [depl1, depl3, ...]}
  """
  def volume_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_volume = &Enum.reject(&1, id_matches)

    Map.update!(state, :volumes_to_provision, remove_matching_volume)
  end

  @doc """
  Removes a network from the list of networks that need to be provisioned.

  The list of networks to be provisioned is expected to be a list of network
  deployments in the key `:networks_to_provision` into the state.

  Example:
  if id matches depl2

  (id, %{networks_to_provision: [depl1, depl2, depl3, ...]}) -> %{networks_to_provision: [depl1, depl3, ...]}
  """
  def network_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_network = &Enum.reject(&1, id_matches)

    Map.update!(state, :networks_to_provision, remove_matching_network)
  end

  def secret_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_secret = &Enum.reject(&1, id_matches)

    state
    |> Map.update!(:secrets_to_provision, remove_matching_secret)
    |> maybe_provision_container()
  end

  def secret_ref_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_secret_ref = &Enum.reject(&1, id_matches)

    state
    |> Map.update!(:secret_refs_to_provision, remove_matching_secret_ref)
    |> maybe_provision_container()
  end

  def provision_secret_refs(%{secret_ref_provisioning_started: true} = state), do: state

  def provision_secret_refs(state) do
    new_state =
      state
      |> Map.put(:secret_ref_provisioning_started, true)
      |> Map.put(:secret_refs_to_provision, [])

    new_state =
      new_state
      |> Map.get(:secret_ref_deployments, [])
      |> Enum.reduce(new_state, &provision_secret_ref/2)

    maybe_provision_container(new_state)
  end

  @doc """
  Removes a device mapping from the list of device mappings that need to be provisioned.

  The list of device mappings to be provisioned is expected to be a list of device mapping
  deployments in the key `:device_mappings_to_provision` into the state.

  Example:
  if id matches depl2

  (id, %{device_mappings_to_provision: [depl1, depl2, depl3, ...]}) -> %{device_mappings_to_provision: [depl1, depl3, ...]}
  """
  def device_mapping_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_device_mapping = &Enum.reject(&1, id_matches)

    Map.update!(state, :device_mappings_to_provision, remove_matching_device_mapping)
  end

  @doc """
  Removes a device request from the list of device requests that need to be provisioned.

  The list of device requests to be provisioned is expected to be a list of device request
  deployments in the key `:device_requests_to_provision` into the state.

  Example:
  if id matches depl2

  (id, %{device_requests_to_provision: [depl1, depl2, depl3, ...]}) -> %{device_requests_to_provision: [depl1, depl3, ...]}
  """
  def device_request_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_device_request = &Enum.reject(&1, id_matches)

    Map.update!(state, :device_requests_to_provision, remove_matching_device_request)
  end

  @doc """
  Removes a file bind from the list of file binds that need to be provisioned.

  The list of file binds to be provisioned is expected to be a list of file
  binds in the key `:file_binds_to_provision` into the state.

  Example:
  if id matches bind2

  (id, %{file_binds_to_provision: [bind1, bind2, bind3, ...]}) -> %{file_binds_to_provision: [bind1, bind3, ...]}
  """
  def file_bind_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_file_bind = &Enum.reject(&1, id_matches)

    Map.update!(state, :file_binds_to_provision, remove_matching_file_bind)
  end

  @doc """
  Removes an env file from the list of env files that need to be provisioned.

  The list of env files to be provisioned is expected to be a list of env
  files in the key `:env_files_to_provision` into the state.

  Example:
  if id matches env2

  (id, %{env_files_to_provision: [env1, env2, env3, ...]}) -> %{env_files_to_provision: [env1, env3, ...]}
  """
  def env_file_ready(id, state) do
    id_matches = &(&1.id == id)

    remove_matching_env_file = &Enum.reject(&1, id_matches)

    Map.update!(state, :env_files_to_provision, remove_matching_env_file)
  end

  @doc """
  Removes a network option from the list of network options that need to be
  provisioned.

  The list of network options to be provisioned is expected to be a list of network
  options in the key `:network_options_to_provision` into the state.

  Example:
  if id matches option2

  (id, %{network_options_to_provision: [option1, option2, option3, ...]}) -> %{network_options_to_provision: [option1, option3, ...]}
  """
  def network_option_ready(id, state) do
    id_matches = &(&1.id == id)

    Map.update!(state, :network_options_to_provision, &Enum.reject(&1, id_matches))
  end

  def provision(state) do
    state
    |> provision_image()
    |> provision_volumes()
    |> provision_networks()
    |> provision_secrets()
    |> provision_device_mappings()
    |> provision_device_requests()
    |> provision_file_binds()
    |> provision_env_files()
    |> provision_network_options()
    |> provision_container()
    |> provision_secret_refs()
  end

  defp provision_secrets(state) do
    new_state = Map.put(state, :secrets_to_provision, [])

    new_state
    |> Map.get(:secret_deployments, [])
    |> Enum.reduce(new_state, &provision_secret/2)
  end

  defp provision_secret_ref(secret_ref_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      SecretRefDeploymentProvisioner.Core.topic(secret_ref_deployment)
    )

    case SecretRefDeploymentProvisioner.provision(
           secret_ref_deployment,
           tenant,
           deployment: deployment
         ) do
      {:ok, _pid} ->
        Map.update(state, :secret_refs_to_provision, [], &[secret_ref_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("secret reference", secret_ref_deployment.id, reason)
        Map.put(state, :provisioning_failed, true)
    end
  end

  defp provision_secret(secret_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      SecretDeploymentProvisioner.Core.topic(secret_deployment)
    )

    case SecretDeploymentProvisioner.provision(
           secret_deployment,
           tenant,
           deployment: deployment
         ) do
      {:ok, _pid} ->
        Map.update(state, :secrets_to_provision, [], &[secret_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("secret", secret_deployment.id, reason)

        state
        |> Map.put(:secret_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_image(state) do
    %{
      image_deployment: image_deployment,
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = image_deployment

    # Subscribe to the image_deployment readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      Image.Deployment.Provisioner.Core.topic(image_deployment)
    )

    case Image.Deployment.Provisioner.provision(
           image_deployment,
           tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.put(state, :image_provisioning, :started)

      {:error, reason} ->
        log_provisioner_start_failed("image", id, reason)

        state
        |> Map.put(:image_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_volumes(state) do
    new_state = Map.put(state, :volumes_to_provision, [])

    new_state
    |> Map.get(:volume_deployments, [])
    |> Enum.reduce(new_state, &provision_volume/2)
  end

  defp provision_volume(volume_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = volume_deployment

    # Subscribe to the volume_deployment readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      Volume.Deployment.Provisioner.Core.topic(volume_deployment)
    )

    # Start the provisioner
    case Volume.Deployment.Provisioner.provision(volume_deployment, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.update(state, :volumes_to_provision, [], &[volume_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("volume", id, reason)

        state
        |> Map.put(:volume_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_networks(state) do
    new_state = Map.put(state, :networks_to_provision, [])

    new_state
    |> Map.get(:network_deployments, [])
    |> Enum.reduce(new_state, &provision_network/2)
  end

  defp provision_network(network_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = network_deployment

    # Subscribe to the network_deployment readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      Network.Deployment.Provisioner.Core.topic(network_deployment)
    )

    # Start the provisioner
    case Network.Deployment.Provisioner.provision(network_deployment, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.update(state, :networks_to_provision, [], &[network_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("network", id, reason)

        state
        |> Map.put(:network_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_device_mappings(state) do
    new_state = Map.put(state, :device_mappings_to_provision, [])

    new_state
    |> Map.get(:device_mapping_deployments, [])
    |> Enum.reduce(new_state, &provision_device_mapping/2)
  end

  defp provision_device_mapping(device_mapping_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = device_mapping_deployment

    # Subscribe to the device_mapping_deployment readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      DeviceMapping.Deployment.Provisioner.Core.topic(device_mapping_deployment)
    )

    # Start the provisioner
    provisioner =
      DeviceMapping.Deployment.Provisioner.provision(
        device_mapping_deployment,
        tenant,
        deployment: deployment,
        mode: state.mode
      )

    case provisioner do
      {:ok, _pid} ->
        Map.update(state, :device_mappings_to_provision, [], &[device_mapping_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("device_mapping", id, reason)

        state
        |> Map.put(:device_mapping_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_device_requests(state) do
    new_state = Map.put(state, :device_requests_to_provision, [])

    new_state
    |> Map.get(:device_request_deployments, [])
    |> Enum.reduce(new_state, &provision_device_request/2)
  end

  defp provision_device_request(device_request_deployment, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = device_request_deployment

    # Subscribe to the device_request_deployment readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      DeviceRequest.Deployment.Provisioner.Core.topic(device_request_deployment)
    )

    # Start the provisioner
    provisioner =
      DeviceRequest.Deployment.Provisioner.provision(
        device_request_deployment,
        tenant,
        deployment: deployment,
        mode: state.mode
      )

    case provisioner do
      {:ok, _pid} ->
        Map.update(state, :device_requests_to_provision, [], &[device_request_deployment | &1])

      {:error, reason} ->
        log_provisioner_start_failed("device_request", id, reason)

        state
        |> Map.put(:device_request_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_file_binds(state) do
    new_state = Map.put(state, :file_binds_to_provision, [])

    new_state
    |> Map.get(:file_binds, [])
    |> Enum.reduce(new_state, &provision_file_bind/2)
  end

  defp provision_file_bind(%FileBind{} = file_bind, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = file_bind

    # Subscribe to the file bind readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      FileBindProvisioner.Core.topic(file_bind)
    )

    # Start the provisioner
    case FileBindProvisioner.provision(file_bind, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.update(state, :file_binds_to_provision, [], &[file_bind | &1])

      {:error, reason} ->
        log_provisioner_start_failed("file_bind", id, reason)

        state
        |> Map.put(:file_bind_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_env_files(state) do
    new_state = Map.put(state, :env_files_to_provision, [])

    new_state
    |> Map.get(:env_files, [])
    |> Enum.reduce(new_state, &provision_env_file/2)
  end

  defp provision_env_file(%EnvFile{} = env_file, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = env_file

    # Subscribe to the env file readiness
    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      EnvFileProvisioner.Core.topic(env_file)
    )

    # Start the provisioner
    case EnvFileProvisioner.provision(env_file, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.update(state, :env_files_to_provision, [], &[env_file | &1])

      {:error, reason} ->
        log_provisioner_start_failed("env_file", id, reason)

        state
        |> Map.put(:env_file_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_network_options(state) do
    new_state = Map.put(state, :network_options_to_provision, [])

    new_state
    |> Map.get(:network_options, [])
    |> Enum.reduce(new_state, &provision_network_option/2)
  end

  defp provision_network_option(%NetworkOption{} = network_option, state) do
    %{
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = network_option

    Phoenix.PubSub.subscribe(
      Edgehog.PubSub,
      NetworkOptionProvisioner.Core.topic(network_option)
    )

    case NetworkOptionProvisioner.provision(network_option, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        Map.update(state, :network_options_to_provision, [], &[network_option | &1])

      {:error, reason} ->
        log_provisioner_start_failed("network_option", id, reason)

        state
        |> Map.put(:network_option_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp provision_container(%{container_provisioning: status} = state)
       when status in [:started, :completed],
       do: state

  defp provision_container(state) do
    %{
      container_deployment: container_deployment,
      deployment: deployment,
      tenant: tenant
    } = state

    %{id: id} = container_deployment

    topic = ContainerProvisioner.Core.topic(container_deployment)

    # Subscribe to the container_deployment readiness
    Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

    # Start the provisioner
    case ContainerProvisioner.provision(container_deployment, tenant,
           deployment: deployment,
           mode: state.mode
         ) do
      {:ok, _pid} ->
        state
        |> Map.update(:containers_to_provision, [], &[container_deployment | &1])
        |> Map.put(:container_provisioning, :started)

      {:error, reason} ->
        log_provisioner_start_failed("container", id, reason)

        state
        |> Map.put(:container_provisioning, :failed)
        |> Map.put(:provisioning_failed, true)
    end
  end

  defp maybe_provision_container(%{provisioning_failed: true} = state), do: state

  defp maybe_provision_container(state) do
    if Enum.empty?(state.secrets_to_provision) and Enum.empty?(state.secret_refs_to_provision) do
      provision_container(state)
    else
      state
    end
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

  def log_provisioning_failed(container_deployment_id) do
    Logger.warning("Container deployment #{container_deployment_id} provisioning failed.")
  end

  def log_provisioner_start_failed(resource_type, resource_id, reason) do
    Logger.warning(
      "Error while starting #{resource_type} #{resource_id} provisioner: #{inspect(reason)}"
    )
  end
end
