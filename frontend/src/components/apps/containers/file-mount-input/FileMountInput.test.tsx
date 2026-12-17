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

import { it, expect, vi } from "vitest";
import { act, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import selectEvent from "react-select-event";
import { createMockEnvironment } from "relay-test-utils";

import { renderWithProviders } from "@/setupTests";
import FileMountInput, {
  type FileBindResult,
  type FileMountInputProps,
  type FileMountInputRef,
} from "./FileMountInput";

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

const renderInput = (props: Partial<FileMountInputProps> = {}) => {
  const relayEnvironment = createMockEnvironment();
  let refValue: FileMountInputRef | null = null;

  renderWithProviders(
    <FileMountInput
      ref={(instance) => {
        refValue = instance;
      }}
      fileMountId="mount-1"
      mountpoint="/etc/app.conf"
      deviceId="device-1"
      {...props}
    />,
    { relayEnvironment },
  );

  return {
    relayEnvironment,
    getRef: () => refValue,
  };
};

const getSpec = async (
  getRef: () => FileMountInputRef | null,
): Promise<FileBindResult | null> => {
  let result: FileBindResult | null = null;
  await act(async () => {
    result = (await getRef()?.getFileBindSpec()) ?? null;
  });
  return result;
};

it("defaults to device, repository, and upload modes with header badges when deviceId is provided", () => {
  renderInput({ required: true });

  expect(screen.getByText("/etc/app.conf")).toBeVisible();
  expect(screen.getByText("Required")).toBeVisible();
  expect(screen.getByLabelText("Device File")).toBeChecked();
  expect(screen.getByLabelText("Repository File")).toBeInTheDocument();
  expect(screen.getByLabelText("Upload")).toBeInTheDocument();
});

it("restricts modes via allowedModes and hides badges when showHeaderBadges is false", () => {
  renderInput({
    required: true,
    allowedModes: ["upload", "repository"],
    showHeaderBadges: false,
  });

  expect(screen.queryByText("Required")).not.toBeInTheDocument();
  expect(screen.queryByLabelText("Device File")).not.toBeInTheDocument();
  expect(screen.getByLabelText("Upload")).toBeChecked();
  expect(screen.getByLabelText("Repository File")).toBeInTheDocument();
});

it("returns repository fileId directly without calling createManagedFileDownloadRequest when deferRepositoryDownload is true", async () => {
  const { relayEnvironment, getRef } = renderInput({
    required: true,
    allowedModes: ["upload", "repository"],
    deferRepositoryDownload: true,
    defaultFileMode: 0o600,
    defaultUserId: 1000,
    defaultGroupId: 1000,
  });

  await userEvent.click(screen.getByLabelText("Repository File"));

  const getReposOp = await waitFor(() => {
    const op = relayEnvironment.mock
      .getAllOperations()
      .find(
        (o) =>
          o.request.node.params.name === "FileMountInput_GetRepositories_Query",
      );
    expect(op).toBeDefined();
    return op!;
  });

  act(() => {
    relayEnvironment.mock.resolve(getReposOp, {
      data: {
        repositories: {
          edges: [{ node: { id: "repo-1", name: "Configs" } }],
        },
      },
    });
  });

  const [repoCombobox] = await screen.findAllByRole("combobox");
  await selectEvent.select(repoCombobox, "Configs", {
    container: document.body,
  });

  const getFilesOp = await waitFor(() => {
    const op = relayEnvironment.mock
      .getAllOperations()
      .find(
        (o) =>
          o.request.node.params.name ===
          "FileMountInput_GetRepositoryFiles_Query",
      );
    expect(op).toBeDefined();
    return op!;
  });

  act(() => {
    relayEnvironment.mock.resolve(getFilesOp, {
      data: {
        repository: {
          id: "repo-1",
          files: {
            edges: [{ node: { id: "file-42", name: "prod.conf" } }],
          },
        },
      },
    });
  });

  const comboboxes = await screen.findAllByRole("combobox");
  await selectEvent.select(comboboxes[1], "prod.conf", {
    container: document.body,
  });

  const result = await getSpec(getRef);

  expect(result).toEqual({
    spec: {
      fileMountId: "mount-1",
      fileId: "file-42",
      fileMode: 0o600,
      userId: 1000,
      groupId: 1000,
    },
  });

  const managedDownloadOps = relayEnvironment.mock
    .getAllOperations()
    .filter(
      (o) =>
        o.request.node.params.name ===
        "FileMountInput_createManagedFileDownloadRequest_Mutation",
    );
  expect(managedDownloadOps).toHaveLength(0);
});
