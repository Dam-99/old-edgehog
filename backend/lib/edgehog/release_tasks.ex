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

defmodule Edgehog.ReleaseTasks do
  @moduledoc """
  A transient startup task that runs Edgehog initialization and migration tasks.

  This task is executed as part of the application supervision tree on startup.
  It checks out a database connection and runs tenant resource migrations via
  `Edgehog.Migrator.run_tenants_migrations/0`. If any migration step fails, it raises
  an error so the supervisor can handle the failure appropriately.
  """

  use Task, restart: :transient

  alias Edgehog.Migrator
  alias Edgehog.Repo

  require Logger

  def start_link(_init_arg), do: Task.start_link(__MODULE__, :ensure_migrated!, [])

  @spec ensure_migrated!() :: :ok
  def ensure_migrated! do
    case Repo.checkout(&do_ensure_migrated!/0) do
      :ok ->
        :ok

      error ->
        Logger.error("Error during edgehog initialization: #{inspect(error)}")

        # Here we raise in order to notify the supervisor something went wrong
        raise "tenant_kek_migration failed"
    end
  end

  defp do_ensure_migrated! do
    with :ok <- Migrator.run_tenants_migrations() do
      Logger.info("Edgehog correctly initialized")

      :ok
    end
  end
end
