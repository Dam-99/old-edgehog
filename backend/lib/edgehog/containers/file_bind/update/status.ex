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

defmodule Edgehog.Containers.FileBind.Update.Status do
  @moduledoc false
  use Ash.Type.Enum,
    values: [
      downloading: "The replacement file is being downloaded to the device.",
      moving: "The replacement file is being moved onto the bound target on the device.",
      completed: "The file bind was replaced successfully.",
      failed: "The file bind replacement failed."
    ]

  def graphql_type(_), do: :file_bind_update_status
end
