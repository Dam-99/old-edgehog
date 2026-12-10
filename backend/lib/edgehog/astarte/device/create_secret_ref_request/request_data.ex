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

defmodule Edgehog.Astarte.Device.CreateSecretRefRequest.RequestData do
  @moduledoc false

  defstruct [
    :id,
    :deploymentId,
    :containerId,
    :secretId,
    :target,
    :uid,
    :gid,
    :mode
  ]

  @type t() :: %__MODULE__{
          id: String.t(),
          deploymentId: String.t(),
          containerId: String.t(),
          secretId: String.t(),
          target: String.t(),
          uid: non_neg_integer(),
          gid: non_neg_integer(),
          mode: non_neg_integer()
        }
end
