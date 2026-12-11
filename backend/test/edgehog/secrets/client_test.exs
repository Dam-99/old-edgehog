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

defmodule Edgehog.Secrets.ClientTest do
  use ExUnit.Case, async: true

  alias Edgehog.Secrets.Client

  describe "populate_vault_headers/2" do
    test "adds X-Vault-Token from options" do
      {headers, _opts} = Client.populate_vault_headers([], token: "my-token")
      assert {"X-Vault-Token", "my-token"} in headers
    end

    test "adds X-Vault-Namespace from options when given" do
      {headers, _opts} = Client.populate_vault_headers([], namespace: "tenant-ns")
      assert {"X-Vault-Namespace", "tenant-ns"} in headers
    end

    test "does not add X-Vault-Namespace when omitted" do
      {headers, _opts} = Client.populate_vault_headers([], token: "my-token")
      refute Enum.any?(headers, fn {k, _v} -> k == "X-Vault-Namespace" end)
    end
  end

  describe "HTTP methods using plug adapter" do
    test "get/3 dispatches GET request and parses response" do
      plug = fn conn ->
        assert conn.method == "GET"
        assert conn.request_path == "/v1/sys/health"
        assert Plug.Conn.get_req_header(conn, "x-vault-token") == ["test-token"]

        conn
        |> Plug.Conn.put_resp_header("content-type", "application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(%{initialized: true}))
      end

      assert {:ok, %Req.Response{status: 200, body: body}} =
               Client.get("/v1/sys/health", [], token: "test-token", plug: plug)

      assert body == %{"initialized" => true}
    end

    test "post/4 sends body and headers" do
      plug = fn conn ->
        assert conn.method == "POST"
        assert conn.request_path == "/v1/transit/keys/test"
        assert Plug.Conn.get_req_header(conn, "x-vault-namespace") == ["ns1"]
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert Jason.decode!(body) == %{"type" => "aes256-gcm96"}

        Plug.Conn.send_resp(conn, 204, "")
      end

      assert {:ok, %Req.Response{status: 204}} =
               Client.post(
                 "/v1/transit/keys/test",
                 Jason.encode!(%{type: "aes256-gcm96"}),
                 [{"Content-Type", "application/json"}],
                 token: "t",
                 namespace: "ns1",
                 plug: plug
               )
    end

    test "delete/3 dispatches DELETE request" do
      plug = fn conn ->
        assert conn.method == "DELETE"
        assert conn.request_path == "/v1/transit/keys/test"
        Plug.Conn.send_resp(conn, 204, "")
      end

      assert {:ok, %Req.Response{status: 204}} =
               Client.delete("/v1/transit/keys/test", [], token: "t", plug: plug)
    end

    test "list/3 sends GET with list=true query parameter" do
      plug = fn conn ->
        assert conn.method == "GET"
        assert conn.query_string == "list=true"

        conn
        |> Plug.Conn.put_resp_header("content-type", "application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(%{data: %{keys: ["key1", "key2"]}}))
      end

      assert {:ok, %Req.Response{status: 200, body: body}} =
               Client.list("/v1/transit/keys", [], token: "t", plug: plug)

      assert body["data"]["keys"] == ["key1", "key2"]
    end
  end
end
