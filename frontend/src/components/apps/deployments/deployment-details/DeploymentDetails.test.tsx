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

/* eslint-disable relay/unused-fields */

import { Suspense } from "react";
import { describe, expect, it, vi } from "vitest";
import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { graphql, useLazyLoadQuery } from "react-relay";
import { createMockEnvironment } from "relay-test-utils";

import type { Deployment_getDeployment_Query } from "@/api/__generated__/Deployment_getDeployment_Query.graphql";
import { renderWithProviders } from "@/setupTests";
import DeploymentDetails from "./DeploymentDetails";

vi.mock("@/components/ui/monaco-editor/MonacoEditor", () => ({
  default: ({
    value,
    onChange,
  }: {
    value: string;
    onChange?: (val: string) => void;
  }) => (
    <textarea
      aria-label="Mock Monaco Editor"
      value={value}
      onChange={(e) => onChange?.(e.target.value)}
    />
  ),
}));

const TEST_QUERY = graphql`
  query DeploymentDetailsTestQuery(
    $deploymentId: ID!
    $first: Int
    $after: String
  ) @relay_test_operation {
    deployment(id: $deploymentId) {
      id
      state
      isReady
      device {
        id
        name
        online
        capabilities
        systemModel {
          id
          name
        }
      }
      release {
        id
        version
        hash
        sourceRelease {
          id
          hash
        }
        application {
          id
          name
          releases {
            edges {
              node {
                id
                version
                systemModels {
                  name
                }
              }
            }
          }
        }
      }
      ...DeploymentDetails_events
      ...DeploymentDetails_containerDeployments
    }
  }
`;

const TestHarness = () => {
  const data = useLazyLoadQuery<Deployment_getDeployment_Query>(TEST_QUERY, {
    deploymentId: "deployment-1",
  });

  if (!data.deployment) return null;

  return (
    <DeploymentDetails
      deploymentRef={data.deployment}
      isDeletingDeployment={false}
      setErrorFeedback={vi.fn()}
      onStart={vi.fn()}
      onStop={vi.fn()}
      onRedeploy={vi.fn()}
      onDelete={vi.fn()}
    />
  );
};

type BuildDeploymentOptions = {
  capabilities?: string[];
  online?: boolean;
  fileBindIsReady?: boolean;
  latestUpdate?: {
    id: string;
    status: "DOWNLOADING" | "MOVING" | "COMPLETED" | "FAILED";
    fileName?: string | null;
    errorMessage?: string | null;
    insertedAt?: string;
    updatedAt?: string;
  } | null;
  runtime?: {
    exitCode?: number;
    healthStatus?: string | null;
    healthFailedCount?: number;
    restartCount?: number;
    oomKilled?: boolean;
  };
};

const buildDeploymentPayload = ({
  capabilities = ["CONTAINER_MANAGEMENT", "FILE_TRANSFER_MOVE"],
  online = true,
  fileBindIsReady = true,
  latestUpdate = null,
  runtime,
}: BuildDeploymentOptions = {}) => ({
  deployment: {
    id: "deployment-1",
    state: "STARTED",
    isReady: true,
    device: {
      id: "device-1",
      name: "Device One",
      online,
      capabilities,
      systemModel: { id: "sm-1", name: "Model A" },
    },
    release: {
      id: "rel-1",
      version: "1.0.0",
      hash: "abc",
      sourceRelease: { id: "src-rel-1", hash: "abc" },
      application: {
        id: "app-1",
        name: "My App",
        releases: { edges: [] },
      },
    },
    events: [],
    containerDeployments: {
      edges: [
        {
          cursor: "c1",
          node: {
            __typename: "ContainerDeployment",
            id: "cd-1",
            state: "RUNNING",
            isReady: true,
            exitCode: runtime?.exitCode ?? 0,
            healthStatus: runtime?.healthStatus ?? "healthy",
            healthFailedCount: runtime?.healthFailedCount ?? 0,
            restartCount: runtime?.restartCount ?? 0,
            oomKilled: runtime?.oomKilled ?? false,
            container: {
              id: "c-spec-1",
              image: { id: "img-1", reference: "nginx:latest" },
            },
            imageDeployment: {
              id: "img-dep-1",
              state: "PULLED",
              isReady: true,
              image: { id: "img-1", reference: "nginx:latest" },
            },
            deviceRequestDeployments: { edges: [] },
            deviceMappingDeployments: { edges: [] },
            networkDeployments: { edges: [] },
            networkOptions: [],
            volumeDeployments: { edges: [] },
            envFiles: [],
            fileBinds: [
              {
                id: "fb-1",
                fileName: "v1.conf",
                fileMode: 0o644,
                userId: 0,
                groupId: 0,
                state: fileBindIsReady ? "available" : "created",
                isReady: fileBindIsReady,
                fileMount: { id: "fm-1", mountpoint: "/etc/nginx/app.conf" },
                fileDownloadRequest: { id: "fdr-1", fileName: "v1.conf" },
                deviceFile: null,
                latestUpdate,
              },
            ],
          },
        },
      ],
      pageInfo: { endCursor: null, hasNextPage: false },
    },
  },
});

const renderDetails = async (opts: BuildDeploymentOptions = {}) => {
  const relayEnvironment = createMockEnvironment();

  renderWithProviders(
    <Suspense fallback="Loading...">
      <TestHarness />
    </Suspense>,
    { relayEnvironment },
  );

  const queryOp = relayEnvironment.mock
    .getAllOperations()
    .find((op) => op.request.node.params.name === "DeploymentDetailsTestQuery");
  expect(queryOp).toBeDefined();

  act(() => {
    relayEnvironment.mock.resolve(queryOp!, {
      data: buildDeploymentPayload(opts),
    });
  });

  // react-hyper-tree mounts children collapsed before its useEffect expands them.
  await waitFor(() => {
    expect(screen.getByText("v1.conf")).toBeVisible();
  });

  return { relayEnvironment };
};

describe("DeploymentDetails file bind editing", () => {
  it("shows inline Edit button with tooltip and opens EditFileBindModal when device supports FILE_TRANSFER_MOVE", async () => {
    await renderDetails();

    expect(screen.getByText("v1.conf")).toBeVisible();
    expect(screen.getByText("/etc/nginx/app.conf")).toBeVisible();

    const editButton = screen.getByRole("button", { name: "Edit" });
    expect(editButton).toBeEnabled();
    expect(editButton).toHaveClass("file-bind-action-btn");
    expect(editButton).not.toHaveClass("p-0");
    expect(editButton).not.toHaveClass("btn-link");

    // eslint-disable-next-line testing-library/no-node-access
    const fileBindRow = editButton.closest(".file-bind-row");
    expect(fileBindRow).not.toBeNull();

    const rowQueries = within(fileBindRow as HTMLElement);
    const fileNameEl = rowQueries.getByText("v1.conf");
    const mountpointEl = rowQueries.getByText("/etc/nginx/app.conf");
    const resourceStateEl = rowQueries.getByText("available");

    expect(
      fileNameEl.compareDocumentPosition(editButton) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(
      mountpointEl.compareDocumentPosition(editButton) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(
      editButton.compareDocumentPosition(resourceStateEl) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    // eslint-disable-next-line testing-library/no-node-access
    expect(resourceStateEl.parentElement).toHaveClass("ms-auto");
    // eslint-disable-next-line testing-library/no-node-access
    expect(editButton.closest(".ms-auto")).toBeNull();

    await userEvent.hover(editButton);
    expect(await screen.findByRole("tooltip")).toHaveTextContent("Edit");

    await userEvent.click(editButton);

    expect(await screen.findByText("Edit File Bind")).toBeVisible();
  });

  it("hides Edit button when device lacks FILE_TRANSFER_MOVE", async () => {
    await renderDetails({ capabilities: ["CONTAINER_MANAGEMENT"] });

    expect(screen.getByText("v1.conf")).toBeVisible();
    expect(
      screen.queryByRole("button", { name: "Edit" }),
    ).not.toBeInTheDocument();
  });

  it("hides Edit button when file bind is not ready", async () => {
    await renderDetails({ fileBindIsReady: false });

    expect(screen.getByText("v1.conf")).toBeVisible();
    expect(
      screen.queryByRole("button", { name: "Edit" }),
    ).not.toBeInTheDocument();
  });

  it("disables Edit button with offline tooltip when device is offline", async () => {
    await renderDetails({ online: false });

    const editButton = screen.getByRole("button", { name: "Edit" });
    expect(editButton).toBeDisabled();

    // eslint-disable-next-line testing-library/no-node-access
    await userEvent.hover(editButton.parentElement!);
    expect(await screen.findByRole("tooltip")).toHaveTextContent(
      "Device is offline.",
    );
  });

  it("shows progress indicator, disables Edit button, and subscribes to live updates while DOWNLOADING or MOVING", async () => {
    const { relayEnvironment } = await renderDetails({
      latestUpdate: {
        id: "upd-1",
        status: "DOWNLOADING",
        fileName: "v2.conf",
        errorMessage: null,
        insertedAt: "2026-11-26T00:00:00Z",
        updatedAt: "2026-11-26T00:00:00Z",
      },
    });

    await waitFor(() => {
      expect(screen.getByText("Downloading")).toBeVisible();
    });

    const editButton = screen.getByRole("button", { name: "Edit" });
    expect(editButton).toBeDisabled();

    // eslint-disable-next-line testing-library/no-node-access
    await userEvent.hover(editButton.parentElement!);
    expect(await screen.findByRole("tooltip")).toHaveTextContent(
      "An update is already in progress for this file bind.",
    );

    const updatesSub = await waitFor(() => {
      const op = relayEnvironment.mock
        .getAllOperations()
        .find(
          (o) =>
            o.request.node.params.name ===
            "FileBindUpdateSubscriber_fileBindUpdatesByFileBind_Subscription",
        );
      expect(op).toBeDefined();
      return op!;
    });

    act(() => {
      relayEnvironment.mock.nextValue(updatesSub, {
        data: {
          fileBindUpdatesByFileBind: {
            created: null,
            updated: {
              id: "upd-1",
              status: "MOVING",
              fileName: "v2.conf",
              errorMessage: null,
              insertedAt: "2026-11-26T00:00:00Z",
              updatedAt: "2026-11-26T00:00:01Z",
              fileBind: {
                id: "fb-1",
                fileName: "v1.conf",
                fileMode: 0o644,
                userId: 0,
                groupId: 0,
                fileDownloadRequest: { id: "fdr-1", fileName: "v1.conf" },
                deviceFile: null,
              },
            },
          },
        },
      });
    });

    await waitFor(() => {
      expect(screen.getByText("Updating")).toBeVisible();
    });

    act(() => {
      relayEnvironment.mock.nextValue(updatesSub, {
        data: {
          fileBindUpdatesByFileBind: {
            created: null,
            updated: {
              id: "upd-1",
              status: "COMPLETED",
              fileName: "v2.conf",
              errorMessage: null,
              insertedAt: "2026-11-26T00:00:00Z",
              updatedAt: "2026-11-26T00:00:02Z",
              fileBind: {
                id: "fb-1",
                fileName: "v2.conf",
                fileMode: 0o600,
                userId: 0,
                groupId: 0,
                fileDownloadRequest: { id: "fdr-2", fileName: "v2.conf" },
                deviceFile: null,
              },
            },
          },
        },
      });
    });

    await waitFor(() => {
      expect(screen.getByText("v2.conf")).toBeVisible();
    });
    expect(screen.queryByText("Updating")).not.toBeInTheDocument();
  });

  it("shows failed indicator with error message while keeping Edit enabled for retry", async () => {
    await renderDetails({
      latestUpdate: {
        id: "upd-err",
        status: "FAILED",
        fileName: "broken.conf",
        errorMessage: "No space left on device",
        insertedAt: "2026-11-26T00:00:00Z",
        updatedAt: "2026-11-26T00:00:01Z",
      },
    });

    const failureBadge = await screen.findByRole("status", {
      name: "No space left on device",
    });
    await waitFor(() => {
      expect(failureBadge).toBeVisible();
    });
    expect(failureBadge).toHaveAttribute("title", "No space left on device");

    const editButton = screen.getByRole("button", { name: "Edit" });
    expect(editButton).toBeEnabled();
  });

  it("renders container runtime details with status styling alongside file binds", async () => {
    await renderDetails({
      runtime: {
        healthStatus: "unhealthy",
        healthFailedCount: 2,
        exitCode: 137,
        restartCount: 3,
        oomKilled: true,
      },
    });

    expect(screen.getByText("Runtime")).toBeVisible();
    await waitFor(() => {
      expect(screen.getByText("Health status")).toBeVisible();
    });

    const unhealthyValue = screen.getByText("Unhealthy");
    expect(unhealthyValue).toBeVisible();
    expect(unhealthyValue).toHaveClass("text-danger");

    expect(screen.getByText("Failed health checks")).toBeVisible();
    const failedChecksValue = screen.getByText("2");
    expect(failedChecksValue).toBeVisible();
    expect(failedChecksValue).toHaveClass("text-danger");

    expect(screen.getByText("Exit code")).toBeVisible();
    const exitCodeValue = screen.getByText("137");
    expect(exitCodeValue).toBeVisible();
    expect(exitCodeValue).toHaveClass("text-danger");

    expect(screen.getByText("Restart count")).toBeVisible();
    expect(screen.getByText("3")).toBeVisible();

    expect(screen.getByText("Out of memory")).toBeVisible();
    const oomValue = screen.getByText("Yes");
    expect(oomValue).toBeVisible();
    expect(oomValue).toHaveClass("text-danger");

    expect(screen.getByText("v1.conf")).toBeVisible();
  });
});
