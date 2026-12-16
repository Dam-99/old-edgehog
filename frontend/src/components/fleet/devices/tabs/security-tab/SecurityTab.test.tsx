/*
 * This file is part of Edgehog.
 *
 * Copyright 2026 SECO Mind Srl
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

import { screen } from "@testing-library/react";
import {
  graphql,
  RelayEnvironmentProvider,
  useLazyLoadQuery,
} from "react-relay";
import { createMockEnvironment, MockPayloadGenerator } from "relay-test-utils";
import { beforeAll, describe, expect, it, vi } from "vitest";

import type { SecurityTabTest_Query } from "@/api/__generated__/SecurityTabTest_Query.graphql";
import DeviceSecurityTab from "@/components/fleet/devices/tabs/security-tab/SecurityTab";
import Tabs from "@/components/ui/tabs/Tabs";
import { renderWithProviders } from "@/setupTests";

const TEST_QUERY = graphql`
  query SecurityTabTest_Query @relay_test_operation {
    device(id: "dev-1") {
      ...SecurityTab_security
    }
  }
`;

const TestRenderer = () => {
  const data = useLazyLoadQuery<SecurityTabTest_Query>(TEST_QUERY, {});
  if (!data.device) return null;
  return (
    <Tabs activeKey="device-security-tab">
      <DeviceSecurityTab deviceRef={data.device} />
    </Tabs>
  );
};

describe("DeviceSecurityTab", () => {
  beforeAll(() => {
    Element.prototype.scrollTo = vi.fn();
  });

  it("renders reported public keys and image policies when capabilities are present", () => {
    const environment = createMockEnvironment();
    environment.mock.queueOperationResolver((operation) =>
      MockPayloadGenerator.generate(operation, {
        Device: () => ({
          capabilities: ["PUBLIC_KEYS", "IMAGE_POLICIES"],
          availablePublicKeys: [{ id: "fp-abc123", status: "Present" }],
          availableImagePolicies: [{ id: "reg-xyz789", status: "Error" }],
        }),
      }),
    );

    renderWithProviders(
      <RelayEnvironmentProvider environment={environment}>
        <TestRenderer />
      </RelayEnvironmentProvider>,
    );

    expect(screen.getByText("Available Public Keys")).toBeInTheDocument();
    expect(screen.getByText("fp-abc123")).toBeInTheDocument();
    expect(screen.getByText("Present")).toBeInTheDocument();
    expect(screen.getByText("Available Image Policies")).toBeInTheDocument();
    expect(screen.getByText("reg-xyz789")).toBeInTheDocument();
    expect(screen.getByText("Error")).toBeInTheDocument();
  });

  it("renders nothing when device lacks both security capabilities", () => {
    const environment = createMockEnvironment();
    environment.mock.queueOperationResolver((operation) =>
      MockPayloadGenerator.generate(operation, {
        Device: () => ({
          capabilities: ["BASE_IMAGE"],
          availablePublicKeys: null,
          availableImagePolicies: null,
        }),
      }),
    );

    renderWithProviders(
      <RelayEnvironmentProvider environment={environment}>
        <TestRenderer />
      </RelayEnvironmentProvider>,
    );

    expect(screen.queryByText("Available Public Keys")).not.toBeInTheDocument();
    expect(
      screen.queryByText("Available Image Policies"),
    ).not.toBeInTheDocument();
  });
});
