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

import { afterEach, describe, expect, it, vi } from "vitest";
import { act, fireEvent, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import selectEvent from "react-select-event";
import { createMockEnvironment } from "relay-test-utils";

import { renderWithProviders } from "@/setupTests";
import EditFileBindModal, { type EditableFileBind } from "./EditFileBindModal";

vi.mock("@/components/ui/monaco-editor/MonacoEditor", () => ({
  default: ({
    value,
    onChange,
  }: {
    value: string;
    onChange?: (val: string) => void;
  }) => (
    <textarea
      aria-label="File content editor"
      value={value}
      onChange={(e) => onChange?.(e.target.value)}
    />
  ),
}));

vi.mock("@/components/files/file-download/file-dropzone/FileDropzone", () => ({
  default: ({ onChange }: { onChange: (files: File[]) => void }) => (
    <input
      type="file"
      aria-label="Upload file"
      onChange={(e) =>
        onChange(e.target.files ? Array.from(e.target.files) : [])
      }
    />
  ),
}));

const GET_REPLACEMENT_UPLOAD_QUERY_NAME =
  "EditFileBindModal_getReplacementUpload_Query";
const UPDATE_FILE_BIND_MUTATION_NAME =
  "EditFileBindModal_updateFileBind_Mutation";
const GET_REPOSITORIES_QUERY_NAME = "FileMountInput_GetRepositories_Query";
const GET_REPOSITORY_FILES_QUERY_NAME =
  "FileMountInput_GetRepositoryFiles_Query";

const baseFileBind: EditableFileBind = {
  id: "file-bind-1",
  fileName: "v1.conf",
  fileMode: 0o644,
  userId: 1000,
  groupId: 1000,
  fileMount: {
    id: "mount-1",
    mountpoint: "/etc/service/app.conf",
  },
};

const renderModal = (fileBind: EditableFileBind = baseFileBind) => {
  const relayEnvironment = createMockEnvironment();
  const onCancel = vi.fn();
  const onSuccess = vi.fn();

  renderWithProviders(
    <EditFileBindModal
      fileBind={fileBind}
      deviceId="device-1"
      onCancel={onCancel}
      onSuccess={onSuccess}
    />,
    { relayEnvironment },
  );

  return { relayEnvironment, onCancel, onSuccess };
};

const waitForOperation = async (
  relayEnvironment: ReturnType<typeof createMockEnvironment>,
  operationName: string,
) => {
  return waitFor(() => {
    const op = relayEnvironment.mock
      .getAllOperations()
      .find((o) => o.request.node.params.name === operationName);
    expect(op).toBeDefined();
    return op!;
  });
};

afterEach(() => {
  vi.restoreAllMocks();
});

describe("EditFileBindModal", () => {
  it("submits text editor upload via replacementUpload -> PUT -> updateFileBind with permissions", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(new Response(null, { status: 200 }));

    const { relayEnvironment, onSuccess } = renderModal();

    expect(screen.getByText("Edit File Bind")).toBeVisible();
    expect(screen.getByText("v1.conf")).toBeVisible();
    expect(screen.queryByLabelText("Device File")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Upload")).toBeChecked();

    const editor = screen.getByLabelText("File content editor");
    fireEvent.change(editor, { target: { value: '{"port":8080}' } });

    await userEvent.click(screen.getByTestId("edit-modal-save-button"));

    const uploadUrlOp = await waitForOperation(
      relayEnvironment,
      GET_REPLACEMENT_UPLOAD_QUERY_NAME,
    );
    expect(uploadUrlOp.request.variables).toEqual({
      id: "file-bind-1",
    });

    act(() => {
      relayEnvironment.mock.resolve(uploadUrlOp, {
        data: {
          fileBind: {
            replacementUpload: {
              uploadUrl: "https://bucket.test/put/key-1",
              storageKey: "key-1",
            },
          },
        },
      });
    });

    const updateOp = await waitForOperation(
      relayEnvironment,
      UPDATE_FILE_BIND_MUTATION_NAME,
    );

    expect(fetchSpy).toHaveBeenCalledWith(
      "https://bucket.test/put/key-1",
      expect.objectContaining({
        method: "PUT",
        body: expect.any(File),
      }),
    );

    expect(updateOp.request.variables).toEqual({
      id: "file-bind-1",
      input: {
        storageKey: "key-1",
        fileName: "/etc/service/app",
        uncompressedFileSizeBytes: 13,
        digest: expect.stringMatching(/^sha256:[0-9a-f]{64}$/),
        encoding: "",
        fileMode: 0o644,
        userId: 1000,
        groupId: 1000,
      },
    });

    act(() => {
      relayEnvironment.mock.resolve(updateOp, {
        data: {
          updateFileBind: {
            result: {
              id: "file-bind-1",
              fileName: "v1.conf",
              fileMode: 0o644,
              userId: 1000,
              groupId: 1000,
              latestUpdate: {
                id: "update-1",
                status: "DOWNLOADING",
                fileName: "app.conf",
                errorMessage: null,
                insertedAt: "2026-11-26T00:00:00Z",
                updatedAt: "2026-11-26T00:00:00Z",
              },
            },
            errors: [],
          },
        },
      });
    });

    await waitFor(() => {
      expect(onSuccess).toHaveBeenCalledTimes(1);
    });
  });

  it("submits file picker upload via replacementUpload -> PUT -> updateFileBind", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(new Response(null, { status: 200 }));

    const { relayEnvironment, onSuccess } = renderModal();

    await userEvent.click(screen.getByText("File Picker"));

    const fileInput = screen.getByLabelText("Upload file");

    const replacementFile = new File(["hello world"], "replacement.yaml", {
      type: "text/yaml",
    });
    await userEvent.upload(fileInput, replacementFile);

    await userEvent.click(screen.getByTestId("edit-modal-save-button"));

    const uploadUrlOp = await waitForOperation(
      relayEnvironment,
      GET_REPLACEMENT_UPLOAD_QUERY_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(uploadUrlOp, {
        data: {
          fileBind: {
            replacementUpload: {
              uploadUrl: "https://bucket.test/put/key-2",
              storageKey: "key-2",
            },
          },
        },
      });
    });

    const updateOp = await waitForOperation(
      relayEnvironment,
      UPDATE_FILE_BIND_MUTATION_NAME,
    );

    expect(fetchSpy).toHaveBeenCalledWith(
      "https://bucket.test/put/key-2",
      expect.objectContaining({
        method: "PUT",
        headers: { "Content-Type": "text/yaml" },
      }),
    );

    expect(updateOp.request.variables).toEqual({
      id: "file-bind-1",
      input: expect.objectContaining({
        storageKey: "key-2",
        fileName: "replacement.yaml",
        uncompressedFileSizeBytes: 11,
      }),
    });

    act(() => {
      relayEnvironment.mock.resolve(updateOp, {
        data: {
          updateFileBind: {
            result: {
              id: "file-bind-1",
              fileName: "v1.conf",
              fileMode: 0o644,
              userId: 1000,
              groupId: 1000,
              latestUpdate: {
                id: "update-2",
                status: "DOWNLOADING",
                fileName: "replacement.yaml",
                errorMessage: null,
                insertedAt: "2026-11-26T00:00:00Z",
                updatedAt: "2026-11-26T00:00:00Z",
              },
            },
            errors: [],
          },
        },
      });
    });

    await waitFor(() => {
      expect(onSuccess).toHaveBeenCalledTimes(1);
    });
  });

  it("submits repository file directly via updateFileBind without requesting upload URL or managed download", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch");
    const { relayEnvironment, onSuccess } = renderModal();

    await userEvent.click(screen.getByLabelText("Repository File"));

    const getReposOp = await waitForOperation(
      relayEnvironment,
      GET_REPOSITORIES_QUERY_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(getReposOp, {
        data: {
          repositories: {
            edges: [{ node: { id: "repo-1", name: "Main Repo" } }],
          },
        },
      });
    });

    const [repoCombobox] = await screen.findAllByRole("combobox");
    await selectEvent.select(repoCombobox, "Main Repo", {
      container: document.body,
    });

    const getFilesOp = await waitForOperation(
      relayEnvironment,
      GET_REPOSITORY_FILES_QUERY_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(getFilesOp, {
        data: {
          repository: {
            id: "repo-1",
            files: {
              edges: [{ node: { id: "repo-file-7", name: "v2.conf" } }],
            },
          },
        },
      });
    });

    const comboboxes = await screen.findAllByRole("combobox");
    await selectEvent.select(comboboxes[1], "v2.conf", {
      container: document.body,
    });

    await userEvent.click(screen.getByTestId("edit-modal-save-button"));

    const updateOp = await waitForOperation(
      relayEnvironment,
      UPDATE_FILE_BIND_MUTATION_NAME,
    );

    expect(updateOp.request.variables).toEqual({
      id: "file-bind-1",
      input: {
        fileId: "repo-file-7",
        fileMode: 0o644,
        userId: 1000,
        groupId: 1000,
      },
    });

    expect(fetchSpy).not.toHaveBeenCalled();

    const extraOps = relayEnvironment.mock
      .getAllOperations()
      .filter((o) =>
        [
          GET_REPLACEMENT_UPLOAD_QUERY_NAME,
          "FileMountInput_createManagedFileDownloadRequest_Mutation",
        ].includes(o.request.node.params.name),
      );
    expect(extraOps).toHaveLength(0);

    act(() => {
      relayEnvironment.mock.resolve(updateOp, {
        data: {
          updateFileBind: {
            result: {
              id: "file-bind-1",
              fileName: "v1.conf",
              fileMode: 0o644,
              userId: 1000,
              groupId: 1000,
              latestUpdate: {
                id: "update-3",
                status: "DOWNLOADING",
                fileName: "v2.conf",
                errorMessage: null,
                insertedAt: "2026-11-26T00:00:00Z",
                updatedAt: "2026-11-26T00:00:00Z",
              },
            },
            errors: [],
          },
        },
      });
    });

    await waitFor(() => {
      expect(onSuccess).toHaveBeenCalledTimes(1);
    });
  });

  it("displays an inline error when presigned PUT fails without closing modal", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(null, { status: 500 }),
    );

    const { relayEnvironment, onSuccess } = renderModal();

    const editor = screen.getByLabelText("File content editor");
    fireEvent.change(editor, { target: { value: "config=1" } });

    await userEvent.click(screen.getByTestId("edit-modal-save-button"));

    const uploadUrlOp = await waitForOperation(
      relayEnvironment,
      GET_REPLACEMENT_UPLOAD_QUERY_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(uploadUrlOp, {
        data: {
          fileBind: {
            replacementUpload: {
              uploadUrl: "https://bucket.test/put/key-fail",
              storageKey: "key-fail",
            },
          },
        },
      });
    });

    expect(
      await screen.findByText("Failed to upload replacement file (HTTP 500)."),
    ).toBeVisible();
    expect(onSuccess).not.toHaveBeenCalled();
  });

  it("displays GraphQL mutation errors inline without closing modal", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(null, { status: 200 }),
    );

    const { relayEnvironment, onSuccess } = renderModal();

    const editor = screen.getByLabelText("File content editor");
    fireEvent.change(editor, { target: { value: "config=2" } });

    await userEvent.click(screen.getByTestId("edit-modal-save-button"));

    const uploadUrlOp = await waitForOperation(
      relayEnvironment,
      GET_REPLACEMENT_UPLOAD_QUERY_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(uploadUrlOp, {
        data: {
          fileBind: {
            replacementUpload: {
              uploadUrl: "https://bucket.test/put/key-err",
              storageKey: "key-err",
            },
          },
        },
      });
    });

    const updateOp = await waitForOperation(
      relayEnvironment,
      UPDATE_FILE_BIND_MUTATION_NAME,
    );

    act(() => {
      relayEnvironment.mock.resolve(updateOp, {
        data: {
          updateFileBind: {
            result: null,
            errors: [
              {
                fields: [],
                message: "an update is already in progress for this file bind",
              },
            ],
          },
        },
      });
    });

    expect(
      await screen.findByText(
        "an update is already in progress for this file bind",
      ),
    ).toBeVisible();
    expect(onSuccess).not.toHaveBeenCalled();
  });
});
