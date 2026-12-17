# This file is part of Edgehog.
#
# Copyright 2021-2026 SECO Mind Srl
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

defmodule EdgehogWeb.Schema.AstarteTypes do
  @moduledoc false
  use Absinthe.Schema.Notation
  use Absinthe.Relay.Schema.Notation, :modern

  @desc """
  Describes hardware-related info of a device.

  It exposes data read by a device's operating system about the underlying \
  hardware.
  """
  object :hardware_info do
    @desc "The architecture of the CPU."
    field :cpu_architecture, :string

    @desc "The reference code of the CPU model."
    field :cpu_model, :string

    @desc "The display name of the CPU model."
    field :cpu_model_name, :string

    @desc "The vendor's name."
    field :cpu_vendor, :string

    @desc "The Bytes count of memory."
    field :memory_total_bytes, :integer
  end

  @desc "Describes the current usage of a storage unit on a device."
  object :storage_unit do
    @desc "The label of the storage unit."
    field :label, non_null(:string)

    @desc "Optional path mounted on the device"
    field :mounts, list_of(:string)

    @desc "Optional name of the storage"
    field :name, :string

    @desc "Optional filesystem of the storage"
    field :fstype, :string

    @desc "Optional kind of storage"
    field :kind, :string

    @desc "The total number of bytes of the storage unit."
    field :total_bytes, :integer

    @desc "The number of free bytes of the storage unit."
    field :free_bytes, :integer
  end

  @desc "Describes the information on the system's base image for a device."
  object :base_image_info do
    @desc "The name of the image."
    field :name, :string

    @desc "The version of the image."
    field :version, :string

    @desc "Human readable build identifier of the image."
    field :build_id, :string

    @desc """
    A unique string that identifies the release, usually the image hash.
    """
    field :fingerprint, :string
  end

  @desc "Describes an operating system of a device."
  object :os_info do
    @desc "The name of the operating system."
    field :name, :string

    @desc "The version of the operating system."
    field :version, :string
  end

  @desc """
  Describes the current status of the operating system of a device.
  """
  object :system_status do
    @desc "The identifier of the performed boot sequence."
    field :boot_id, :string

    @desc "The number of free bytes of memory."
    field :memory_free_bytes, :integer

    @desc "The number of running tasks on the system."
    field :task_count, :integer

    @desc "The number of milliseconds since the last system boot."
    field :uptime_milliseconds, :integer

    @desc "The date at which the system status was read."
    field :timestamp, non_null(:datetime)
  end

  @desc """
  Describes the list of WiFi Access Points found by the device.
  """
  object :wifi_scan_result do
    @desc "The channel used by the Access Point."
    field :channel, :integer

    @desc "Indicates whether the device is connected to the Access Point."
    field :connected, :boolean

    @desc "The ESSID advertised by the Access Point."
    field :essid, :string

    @desc "The MAC address advertised by the Access Point."
    field :mac_address, :string

    @desc "The power of the radio signal, measured in dBm."
    field :rssi, :integer

    @desc "The date at which the device found the Access Point."
    field :timestamp, non_null(:datetime)
  end

  @desc "Describes the status of a container on a device."
  object :container_status do
    @desc "The identifier of the container."
    field :id, :string

    @desc "The status of the container."
    field :status, :string
  end

  @desc "Describes an Edgehog runtime."
  object :runtime_info do
    @desc "The name of the Edgehog runtime."
    field :name, :string

    @desc "The version of the Edgehog runtime."
    field :version, :string

    @desc "The environment of the Edgehog runtime."
    field :environment, :string

    @desc "The URL that uniquely identifies the Edgehog runtime implementation."
    field :url, :string
  end

  @desc "Supported file transfer target kinds."
  enum :file_transfer_target do
    value :storage, description: "Persist file on device storage"
    value :streaming, description: "Process file without storing"
    value :filesystem, description: "Persist file on device filesystem"
  end

  @desc "Supported encodings for file transfer targets."
  object :file_transfer_target_capabilities do
    @desc "Supported encodings for storage transfers."
    field :storage, list_of(:string)

    @desc "Supported encodings for filesystem transfers."
    field :filesystem, list_of(:string)

    @desc "Supported encodings for streaming transfers."
    field :streaming, list_of(:string)
  end

  @desc "Describes file transfer capabilities supported by the device."
  object :file_transfer_capabilities do
    @desc "Whether UNIX permissions and ownership are supported."
    field :unix_permissions, :boolean

    @desc "File transfer capabilities for server-to-device transfers."
    field :server_to_device, :file_transfer_target_capabilities

    @desc "File transfer capabilities for device-to-server transfers."
    field :device_to_server, :file_transfer_target_capabilities
  end

  @desc "Describe the available images on the device."
  object :image_status do
    @desc "The image resource id."
    field :id, :string

    @desc "Whether the image is pulled or not."
    field :pulled, :boolean

    @desc "Whether the image signature has been verified or not."
    field :verified, :boolean

    @desc "The status of the image."
    field :status, :string do
      resolve fn image, _, _ ->
        status =
          case image.status do
            nil -> nil
            value -> value |> Atom.to_string() |> Macro.camelize()
          end

        {:ok, status}
      end
    end

    @desc "The Docker image id."
    field :image_id, :string

    @desc "The repository tags associated with the image."
    field :repo_tags, list_of(:string)

    @desc "The repository digests associated with the image."
    field :repo_digests, list_of(:string)

    @desc "Total size of the image in bytes"
    field :size, :integer
  end

  @desc "Describes the status of a deployment on a device."
  object :deployment_status do
    @desc "The deployment id."
    field :id, :string

    @desc "The deployment status, can be :stopped or :started"
    field :status, :string
  end

  @desc "Describes the status of a volume on a device."
  object :volume_status do
    @desc "The volume id."
    field :id, :string

    @desc "The volume status, whether it was created or not."
    field :created, :boolean
  end

  @desc "The status of a network on the device."
  enum :available_network_status do
    value :received, description: "The network request has been received by the device."
    value :missing, description: "The network is missing on the device."
    value :present, description: "The network is present on the device."
    value :error, description: "An error occurred while creating or managing the network."
  end

  @desc "Describe the available networks on the device."
  object :network_status do
    @desc "The network id."
    field :id, :string

    @desc "Whether the network has been created."
    field :created, :boolean

    @desc "The status of the network on the device."
    field :status, :available_network_status

    @desc "List of subnets defined in the network's IPAM status, as reported by Docker."
    field :status_ipam_subnets, list_of(:string)

    @desc "Number of IP addresses currently in use or reserved within each subnet."
    field :status_ipam_ips_in_use, list_of(:integer)

    @desc "Number of IP addresses available for dynamic allocation within each subnet's IP range."
    field :status_ipam_dynamic_ips_available, list_of(:integer)

    @desc "List of subnets configured in the Docker network's IPAM settings."
    field :ipam_config_subnets, list_of(:string)

    @desc "List of IP ranges configured for dynamic address allocation."
    field :ipam_config_ip_ranges, list_of(:string)

    @desc "List of gateway addresses configured for each subnet."
    field :ipam_config_gateways, list_of(:string)
  end

  @desc "Describe the available device mappings on the device."
  object :device_mapping_status do
    @desc "The device mapping id."
    field :id, :string

    @desc "Whether the device referenced in the mapping is present or not."
    field :present, :boolean
  end

  @desc "Describe the available device requests on the device."
  object :device_request_status do
    @desc "The device request id."
    field :id, :string

    @desc "Whether the device referenced in the request is present or not."
    field :present, :boolean
  end

  @desc "Describe the available file binds on the device."
  object :file_bind_status do
    @desc "The file bind id."
    field :id, :string

    @desc "The target file id."
    field :target_id, :string

    @desc "The id of the deployment the file bind belongs to."
    field :deployment_id, :string

    @desc "The target file type."
    field :target_type, :string

    @desc "Where the file is mounted onto the container."
    field :mountpoint, :string

    @desc "The binding options."
    field :options, :string
  end

  @desc "Describe the available env files on the device."
  object :env_file_status do
    @desc "The env file id."
    field :id, :string
  end

  @desc "The status of network options on the device."
  enum :available_network_option_status do
    value :present, description: "The network options are present on the device."
    value :error, description: "An error occurred while applying the network options."
  end

  @desc "Describe the available network options on the device."
  object :network_option_status do
    @desc "The network options id."
    field :id, :string

    @desc "The network options status."
    field :status, :available_network_option_status
  end

  @desc "Describe the available public keys on the device."
  object :public_key_status do
    @desc "The public key fingerprint (key id)."
    field :id, :string

    @desc "The status of the public key on the device."
    field :status, :string do
      resolve fn public_key_status, _, _ ->
        {:ok, format_status(public_key_status.status)}
      end
    end
  end

  @desc "Describe the available image policies on the device."
  object :image_policy_status do
    @desc "The image policy registry id."
    field :id, :string

    @desc "The status of the image policy on the device."
    field :status, :string do
      resolve fn image_policy_status, _, _ ->
        {:ok, format_status(image_policy_status.status)}
      end
    end
  end

  @desc "Describes the status of a secret on a device."
  object :secret_status do
    @desc "The secret id."
    field :id, :string

    @desc "The secret status, can be :received, :missing, :created or :error"
    field :status, :string do
      resolve fn secret_status, _, _ ->
        {:ok, format_status(secret_status.status)}
      end
    end
  end

  @desc "Describes the status of a secret reference on a device."
  object :secret_ref_status do
    @desc "The secret reference id."
    field :id, :string

    @desc "The secret reference status, can be :received, :missing, :available or :error"
    field :status, :string do
      resolve fn secret_ref_status, _, _ ->
        {:ok, format_status(secret_ref_status.status)}
      end
    end
  end

  defp format_status(nil), do: nil
  defp format_status(value) when is_atom(value), do: value |> Atom.to_string() |> Macro.camelize()
end
