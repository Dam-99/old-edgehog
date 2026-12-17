# This file is part of Edgehog.
#
# Copyright 2024-2026 SECO Mind Srl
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

defmodule Edgehog.Containers do
  @moduledoc false
  use Ash.Domain,
    extensions: [
      AshGraphql.Domain,
      Ash.Authorizer
    ]

  alias Edgehog.Containers.Application
  alias Edgehog.Containers.Container
  alias Edgehog.Containers.DeploymentContainerDeployment
  alias Edgehog.Containers.ImageCredentials
  alias Edgehog.Containers.ImagePolicy
  alias Edgehog.Containers.Network
  alias Edgehog.Containers.PublicKey
  alias Edgehog.Containers.Release
  alias Edgehog.Containers.Release.Deployment
  alias Edgehog.Containers.Release.Deployment.ReadyAction
  alias Edgehog.Containers.Release.Deployment.ReadyAction.Upgrade
  alias Edgehog.Containers.Secret
  alias Edgehog.Containers.Volume
  alias Edgehog.Containers.Volume.Deployment, as: VolumeDeployment

  authorization do
    authorize :when_requested
  end

  graphql do
    root_level_errors? true

    queries do
      list Application, :applications, :read do
        description "Returns all the available applications."
        paginate_with :keyset
        relay? true
      end

      get ImageCredentials, :image_credentials, :read do
        description "Returns the desired image credentials."
      end

      list ImageCredentials, :list_image_credentials, :plain_image_credentials do
        description "Returns all available image credentials."
        paginate_with :keyset
        relay? true
      end

      get Application, :application, :read do
        description "Returns the desired application."
      end

      get Release, :release, :read do
        description "Returns the desired release."
      end

      get Volume, :volume, :read do
        description "Returns the desired volume."
      end

      list Volume, :volumes, :plain_volumes do
        description "Returns all available volumes."
        paginate_with :keyset
        relay? true
      end

      get Network, :network, :read do
        description "Returns the desired network."
      end

      list Network, :networks, :plain_networks do
        description "Returns all available networks."
        paginate_with :keyset
        relay? true
      end

      list Deployment, :deployments, :read do
        description "Returns all available deployments."
        paginate_with :keyset
        relay? true
      end

      get Deployment, :deployment, :read do
        description "Returns the desired deployment."
      end

      list Container, :containers, :plain_containers do
        description "Returns all available containers"
        paginate_with :keyset
        relay? true
      end

      get Container, :container, :read do
        description "Returns the desired container"
      end

      get Edgehog.Containers.FileBind, :file_bind, :read do
        description "Returns the desired file bind, including the presigned upload URL for target-less binds."
      end

      get Edgehog.Containers.EnvFile, :env_file, :read do
        description "Returns the desired env file, including the presigned upload URL for target-less env files."
      end

      get Edgehog.Containers.AllowedRegistry, :allowed_registry, :read do
        description "Returns the desired allowed registry."
      end

      list Edgehog.Containers.AllowedRegistry, :allowed_registries, :read do
        description "Returns all available allowed registries."
        paginate_with :keyset
        relay? true
      end

      get PublicKey, :public_key, :read do
        description "Returns the desired public key."
      end

      list PublicKey, :public_keys, :read do
        description "Returns all available public keys."
        paginate_with :keyset
        relay? true
      end

      get ImagePolicy, :image_policy, :read do
        description "Returns the desired image policy."
      end

      list ImagePolicy, :image_policies, :read do
        description "Returns all available image policies."
        paginate_with :keyset
        relay? true
      end

      list Secret, :secrets, :read do
        description "Returns all the available secrets."
        paginate_with :keyset
        relay? true
      end
    end

    mutations do
      create Application, :create_application, :create do
        description "Create a new application."

        relay_id_translations input: [
                                initial_release: [
                                  containers: [
                                    image: [image_credentials_id: :image_credentials],
                                    networks: [
                                      id: :network
                                    ],
                                    volumes: [
                                      id: :volume
                                    ]
                                  ],
                                  required_system_models: [
                                    id: :system_model
                                  ]
                                ]
                              ]
      end

      destroy Application, :delete_application, :destroy

      update Application, :update_application, :update do
        description "Update an application."
      end

      create Release, :create_release, :create do
        description "Create a new release."

        relay_id_translations input: [
                                application_id: :application,
                                containers: [
                                  id: :container,
                                  volumes: [
                                    id: :volume
                                  ],
                                  networks: [
                                    id: :network
                                  ]
                                ],
                                container_dependencies: [
                                  container_id: :container,
                                  dependency_id: :container
                                ],
                                required_system_models: [
                                  id: :system_model
                                ]
                              ]
      end

      update Release, :update_release, :update do
        description "Update a release."
        read_action :plain_releases

        relay_id_translations input: [
                                containers: [
                                  id: :container
                                ],
                                container_dependencies: [
                                  container_id: :container,
                                  dependency_id: :container
                                ],
                                required_system_models: [
                                  id: :system_model
                                ]
                              ]
      end

      create Container, :create_container, :create_and_relate do
        description "Create a new container"

        relay_id_translations input: [
                                image: [image_credentials_id: :image_credentials],
                                networks: [id: :network],
                                volumes: [id: :volume],
                                file_mounts: [default_file_id: :file],
                                secret_refs: [secret_id: :secret]
                              ]
      end

      update Container, :update_container, :update do
        description "Update a container."
        read_action :plain_containers

        relay_id_translations input: [
                                image: [image_credentials_id: :image_credentials],
                                networks: [id: :network],
                                volumes: [id: :volume],
                                file_mounts: [default_file_id: :file],
                                secret_refs: [secret_id: :secret]
                              ]
      end

      destroy Container, :delete_container, :destroy

      create ImageCredentials, :create_image_credentials, :create do
        description "Create image credentials."
      end

      update ImageCredentials, :update_image_credentials, :update do
        description "Update image credentials."
        read_action :plain_image_credentials
      end

      destroy ImageCredentials, :delete_image_credentials, :destroy

      create Volume, :create_volume, :create do
        description "Create a new volume."
      end

      update Volume, :update_volume, :update do
        description "Update a volume."
        read_action :plain_volumes
      end

      destroy Volume, :delete_volume, :destroy do
        description "Delete a volume if not used by any container."
      end

      update VolumeDeployment, :send_volume_command, :send_command do
        description "Send a command to a volume deployment."
        args [:command]
      end

      create Network, :create_network, :create do
        description "Create a new network."
      end

      update Network, :update_network, :update do
        description "Update a network."
        read_action :plain_networks
      end

      destroy Network, :delete_network, :destroy do
        description "Delete a network if not used by any container."
      end

      create Deployment, :deploy_release, :deploy do
        description "Deploy the application on a device"

        relay_id_translations input: [
                                release_id: :release,
                                device_id: :device,
                                configs: [
                                  container_id: :container,
                                  file_binds: [
                                    device_file_id: :device_file,
                                    file_download_request_id: :file_download_request,
                                    file_mount_id: :container_file_mount
                                  ],
                                  env_files: [
                                    device_file_id: :device_file,
                                    file_download_request_id: :file_download_request
                                  ],
                                  network_options: [
                                    network_id: :network
                                  ]
                                ]
                              ]
      end

      update Deployment, :start_deployment, :start
      update Deployment, :stop_deployment, :stop
      update Deployment, :delete_deployment, :delete
      update Deployment, :send_deployment, :send_deployment

      update Deployment, :upgrade_deployment, :upgrade_release do
        relay_id_translations input: [
                                target: :release,
                                configs: [
                                  container_id: :container,
                                  file_binds: [
                                    device_file_id: :device_file,
                                    file_download_request_id: :file_download_request,
                                    file_mount_id: :container_file_mount
                                  ],
                                  env_files: [
                                    device_file_id: :device_file,
                                    file_download_request_id: :file_download_request
                                  ],
                                  network_options: [
                                    network_id: :network
                                  ]
                                ]
                              ]
      end

      update Edgehog.Containers.FileBind, :mark_file_bind_as_uploaded, :mark_as_uploaded do
        description "Marks the file uploaded through the presigned upload URL as uploaded."
      end

      update Edgehog.Containers.FileBind, :update_file_bind, :update_file do
        description "Initiates an asynchronous in-place file replacement for a deployed container file bind."
        relay_id_translations input: [file_id: :file]
      end

      update Edgehog.Containers.EnvFile, :mark_env_file_as_uploaded, :mark_as_uploaded do
        description "Marks the file uploaded through the presigned upload URL as uploaded."
      end

      destroy Release, :delete_release, :destroy do
        description "Delete a release and cleanup dangling resources"
      end

      create Edgehog.Containers.AllowedRegistry, :create_allowed_registry, :create do
        description "Creates a new allowed registry."
      end

      update Edgehog.Containers.AllowedRegistry, :update_allowed_registry, :update do
        description "Updates an existing allowed registry."
      end

      destroy Edgehog.Containers.AllowedRegistry, :delete_allowed_registry, :destroy do
        description "Deletes an allowed registry."
      end

      create PublicKey, :create_public_key, :create do
        description "Creates a new public key for container image signature verification."
      end

      update PublicKey, :update_public_key, :update do
        description "Updates an existing public key."
      end

      update PublicKey, :delete_public_key, :delete do
        description "Marks a public key for deletion and starts a fleet-wide unset campaign."
      end

      create ImagePolicy, :create_image_policy, :create do
        description "Creates a new container image verification policy."

        relay_id_translations input: [public_key_id: :public_key]
      end

      update ImagePolicy, :update_image_policy, :update do
        description "Updates an existing container image verification policy."

        relay_id_translations input: [public_key_id: :public_key]
      end

      update ImagePolicy, :delete_image_policy, :delete do
        description "Marks an image policy for deletion and starts a fleet-wide unset campaign."
      end

      create Secret, :create_secret, :create do
        description "Creates a new secret."
      end
    end
  end

  resources do
    resource Application

    resource Edgehog.Containers.Container do
      define :fetch_container, action: :read, get_by: [:id]
      define :containers_with_image, action: :filter_by_image, args: [:image_id]
    end

    resource Edgehog.Containers.Container.FileMount

    resource Edgehog.Containers.Container.Deployment do
      define :deploy_container, action: :deploy, args: [:container, :device]
      define :destroy_container_deployment, action: :destroy
      define :fetch_container_deployment, action: :read, get_by_identity: :container_instance
      define :mark_container_deployment_as_sent, action: :mark_as_sent
      define :mark_container_deployment_as_received, action: :mark_as_received
      define :mark_container_deployment_as_missing, action: :mark_as_missing
      define :mark_container_deployment_as_creating, action: :mark_as_creating
      define :mark_container_deployment_as_created, action: :mark_as_created
      define :mark_container_deployment_as_starting, action: :mark_as_starting
      define :mark_container_deployment_as_running, action: :mark_as_running
      define :mark_container_deployment_as_stopping, action: :mark_as_stopping
      define :mark_container_deployment_as_stopped, action: :mark_as_stopped
      define :mark_container_deployment_as_deleting, action: :mark_as_deleting
      define :mark_container_deployment_as_errored, action: :mark_as_errored
      define :update_container_deployment_from_device, action: :update_from_device
    end

    resource Deployment do
      define :deploy, action: :deploy, args: [:release_id, :device_id]
      define :destroy_deployment, action: :destroy
      define :fetch_deployment, action: :read, get_by: [:id]
      define :delete_deployment, action: :destroy
      define :deployments_with_release, action: :filter_by_release, args: [:release_id]

      define :deployment_by_identity,
        action: :by_device_and_release,
        args: [:device_id, :application_id, :version]

      define :run_ready_actions, action: :run_ready_actions
      define :set_deployment_state, action: :set_state
      define :send_deployment, action: :send_deployment

      define :mark_deployment_as_sent, action: :mark_as_sent
      define :mark_deployment_as_started, action: :mark_as_started
      define :mark_deployment_as_stopped, action: :mark_as_stopped
      define :mark_deployment_as_timed_out, action: :mark_as_timed_out
    end

    resource Edgehog.Containers.Image do
      define :fetch_image, action: :read, get_by: [:id]
      define :destroy_image_if_dangling, action: :destroy_if_dangling
    end

    resource Edgehog.Containers.Image.Deployment do
      define :deploy_image, action: :deploy, args: [:image, :device]
      define :destroy_image_deployment, action: :destroy
      define :fetch_image_deployment, action: :read, get_by_identity: :image_instance
      define :mark_image_deployment_as_sent, action: :mark_as_sent
      define :mark_image_deployment_as_unpulled, action: :mark_as_unpulled
      define :mark_image_deployment_as_pulled, action: :mark_as_pulled
      define :mark_image_deployment_as_errored, action: :mark_as_errored, args: [:message]
      define :update_image_deployment, action: :update
    end

    resource ImageCredentials

    resource Release do
      define :fetch_release, action: :read, get_by: [:id]
      define :delete_release, action: :destroy
    end

    resource Edgehog.Containers.ReleaseContainers do
      define :releases_with_container,
        action: :releases_by_container,
        args: [:container_id]
    end

    resource Edgehog.Containers.ReleaseSystemModel

    resource Network

    resource Edgehog.Containers.Network.Deployment do
      define :deploy_network, action: :deploy, args: [:network, :device]
      define :destroy_network_deployment, action: :destroy
      define :fetch_network_deployment, action: :read, get_by_identity: :network_instance
      define :mark_network_deployment_as_sent, action: :mark_as_sent
      define :mark_network_deployment_as_available, action: :mark_as_available
      define :mark_network_deployment_as_unavailable, action: :mark_as_unavailable
      define :mark_network_deployment_as_errored, action: :mark_as_errored, args: [:message]
      define :update_network_deployment, action: :update
    end

    resource Edgehog.Containers.ContainerDeploymentNetworkDeployment

    resource Volume

    resource Edgehog.Containers.Volume.Deployment do
      define :deploy_volume, action: :deploy, args: [:volume, :device]
      define :destroy_volume_deployment, action: :destroy
      define :fetch_volume_deployment, action: :read, get_by_identity: :volume_instance
      define :mark_volume_deployment_as_sent, action: :mark_as_sent
      define :mark_volume_deployment_as_available, action: :mark_as_available
      define :mark_volume_deployment_as_unavailable, action: :mark_as_unavailable
      define :mark_volume_deployment_as_errored, action: :mark_as_errored, args: [:message]
    end

    resource Edgehog.Containers.ContainerDeploymentVolumeDeployment

    resource Edgehog.Containers.DeviceMapping

    resource Edgehog.Containers.DeviceMapping.Deployment do
      define :deploy_device_mapping,
        action: :deploy,
        args: [:device_mapping, :device]

      define :destroy_device_mapping_deployment, action: :destroy

      define :fetch_device_mapping_deployment,
        action: :read,
        get_by_identity: :device_mapping_instance

      define :mark_device_mapping_deployment_as_sent, action: :mark_as_sent
      define :mark_device_mapping_deployment_as_present, action: :mark_as_present
      define :mark_device_mapping_deployment_as_not_present, action: :mark_as_not_present

      define :mark_device_mapping_deployment_as_errored,
        action: :mark_as_errored,
        args: [:message]
    end

    resource Edgehog.Containers.DeviceRequest

    resource Edgehog.Containers.DeviceRequest.Deployment do
      define :deploy_device_request,
        action: :deploy,
        args: [:device_request, :device]

      define :destroy_device_request_deployment, action: :destroy

      define :fetch_device_request_deployment,
        action: :read,
        get_by_identity: :device_request_instance

      define :mark_device_request_deployment_as_sent, action: :mark_as_sent
      define :mark_device_request_deployment_as_present, action: :mark_as_present
      define :mark_device_request_deployment_as_not_present, action: :mark_as_not_present
    end

    resource Edgehog.Containers.ContainerDeploymentDeviceRequestDeployment

    resource Edgehog.Containers.ContainerDeploymentDeviceMappingDeployment

    resource DeploymentContainerDeployment

    resource ReadyAction
    resource Upgrade

    resource Edgehog.Containers.ContainerNetwork do
      define :containers_with_network,
        action: :containers_by_network,
        args: [:network_id]
    end

    resource Edgehog.Containers.ContainerVolume do
      define :containers_with_volume,
        action: :containers_by_volume,
        args: [:volume_id]
    end

    resource ReadyAction do
      define :run_ready_action, action: :run
    end

    resource Upgrade
    resource DeploymentContainerDeployment
    resource Edgehog.Containers.ReleaseContainerDependencies

    resource Edgehog.Containers.FileBind do
      define :fetch_file_bind, action: :read, get_by: [:id]
      define :list_file_binds_with_objects, action: :with_objects
      define :mark_file_bind_as_uploaded, action: :mark_as_uploaded
      define :mark_file_bind_as_sent, action: :mark_as_sent
      define :mark_file_bind_as_available, action: :mark_as_available
      define :mark_file_bind_as_unavailable, action: :mark_as_unavailable
      define :mark_file_bind_as_errored, action: :mark_as_errored, args: [:message]
      define :update_file_bind, action: :update_file
      define :apply_file_bind_update, action: :apply_file_update
      define :destroy_file_bind, action: :destroy
    end

    resource Edgehog.Containers.FileBind.Update do
      define :create_file_bind_update, action: :create
      define :mark_file_bind_update_as_moving, action: :mark_as_moving
      define :complete_file_bind_update, action: :complete
      define :fail_file_bind_update, action: :fail
    end

    resource Edgehog.Containers.EnvFile do
      define :fetch_env_file, action: :read, get_by: [:id]
      define :mark_env_file_as_uploaded, action: :mark_as_uploaded
      define :mark_env_file_as_sent, action: :mark_as_sent
      define :mark_env_file_as_available, action: :mark_as_available
      define :mark_env_file_as_unavailable, action: :mark_as_unavailable
      define :mark_env_file_as_errored, action: :mark_as_errored, args: [:message]
      define :destroy_env_file, action: :destroy
    end

    resource Edgehog.Containers.NetworkOption do
      define :fetch_network_option, action: :read, get_by: [:id]
      define :mark_network_option_as_sent, action: :mark_as_sent
      define :mark_network_option_as_available, action: :mark_as_available
      define :mark_network_option_as_unavailable, action: :mark_as_unavailable
      define :mark_network_option_as_errored, action: :mark_as_errored, args: [:message]
      define :destroy_network_option, action: :destroy
    end

    resource Edgehog.Containers.AllowedRegistry

    resource Edgehog.Containers.PublicKey do
      define :fetch_public_key, action: :read, get_by: [:id]
      define :fetch_public_key_by_fingerprint, action: :read, get_by: [:fingerprint]
      define :list_user_defined_public_keys, action: :user_defined
      define :register_device_public_key, action: :from_device, args: [:fingerprint]
      define :update_public_key, action: :update
      define :delete_public_key, action: :delete
      define :destroy_public_key, action: :destroy
    end

    resource Edgehog.Containers.ImagePolicy do
      define :fetch_image_policy, action: :read, get_by: [:id]
      define :fetch_image_policy_by_registry_id, action: :read, get_by: [:registry_id]
      define :list_user_defined_image_policies, action: :user_defined
      define :update_image_policy, action: :update
      define :delete_image_policy, action: :delete
      define :destroy_image_policy, action: :destroy
    end

    resource Edgehog.Containers.Secret
    resource Edgehog.Containers.SecretRef

    resource Edgehog.Containers.ContainerDeploymentSecretDeployment
    resource Edgehog.Containers.ContainerDeploymentSecretRefDeployment

    resource Edgehog.Containers.Secret.Deployment do
      define :fetch_secret_deployment, action: :read, get_by_identity: :secret_instance
      define :mark_secret_deployment_as_received, action: :mark_as_received
      define :mark_secret_deployment_as_missing, action: :mark_as_missing
      define :mark_secret_deployment_as_created, action: :mark_as_created
      define :mark_secret_deployment_as_errored, action: :mark_as_errored
      define :destroy_secret_deployment, action: :destroy
    end

    resource Edgehog.Containers.SecretRef.Deployment do
      define :fetch_secret_ref_deployment, action: :read, get_by_identity: :secret_ref_instance
      define :mark_secret_ref_deployment_as_received, action: :mark_as_received
      define :mark_secret_ref_deployment_as_missing, action: :mark_as_missing
      define :mark_secret_ref_deployment_as_available, action: :mark_as_available
      define :mark_secret_ref_deployment_as_errored, action: :mark_as_errored
      define :destroy_secret_ref_deployment, action: :destroy
    end
  end
end
