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

import React, { useCallback, useRef, useState } from "react";
import { FormattedMessage, useIntl } from "react-intl";
import {
  fetchQuery,
  graphql,
  useMutation,
  useRelayEnvironment,
  type UseMutationConfig,
} from "react-relay/hooks";
import type { Disposable, MutationParameters } from "relay-runtime";

import type { EditFileBindModal_getReplacementUpload_Query } from "@/api/__generated__/EditFileBindModal_getReplacementUpload_Query.graphql";
import type {
  EditFileBindModal_updateFileBind_Mutation,
  UpdateFileBindInput,
} from "@/api/__generated__/EditFileBindModal_updateFileBind_Mutation.graphql";

import FileMountInput, {
  type FileMountInputRef,
  type MountMode,
} from "@/components/apps/containers/file-mount-input/FileMountInput";
import Alert from "@/components/ui/alert/Alert";
import EditModal from "@/components/ui/edit-modal/EditModal";

const GET_REPLACEMENT_UPLOAD_QUERY = graphql`
  query EditFileBindModal_getReplacementUpload_Query($id: ID!) {
    fileBind(id: $id) {
      replacementUpload {
        uploadUrl
        storageKey
      }
    }
  }
`;

const UPDATE_FILE_BIND_MUTATION = graphql`
  mutation EditFileBindModal_updateFileBind_Mutation(
    $id: ID!
    $input: UpdateFileBindInput!
  ) {
    updateFileBind(id: $id, input: $input) {
      result {
        id
        fileName
        fileMode
        userId
        groupId
        latestUpdate {
          id
          status
          fileName
          errorMessage
          insertedAt
          updatedAt
        }
      }
      errors {
        fields
        message
      }
    }
  }
`;

const ALLOWED_MODES: MountMode[] = ["upload", "repository"];

export type EditableFileBind = {
  id: string;
  fileName?: string | null;
  fileMode?: number | null;
  userId?: number | null;
  groupId?: number | null;
  fileMount: {
    id: string;
    mountpoint: string;
  };
};

type EditFileBindModalProps = {
  fileBind: EditableFileBind;
  deviceId: string;
  onCancel: () => void;
  onSuccess: () => void;
};

const formatErrors = (
  errors: ReadonlyArray<{
    readonly fields?: ReadonlyArray<string | null> | null;
    readonly message?: string | null;
  }>,
): string =>
  errors
    .map(({ fields, message }) => {
      const validFields = fields?.filter((field): field is string => !!field);
      return validFields?.length
        ? `${validFields.join(" ")} ${message ?? ""}`.trim()
        : (message ?? "");
    })
    .filter(Boolean)
    .join(". ");

const commitMutationAsync = <TMutation extends MutationParameters>(
  commit: (config: UseMutationConfig<TMutation>) => Disposable,
  variables: TMutation["variables"],
): Promise<TMutation["response"]> =>
  new Promise((resolve, reject) => {
    commit({
      variables,
      onCompleted: (data, errors) => {
        if (errors?.length) {
          reject(new Error(formatErrors(errors)));
          return;
        }
        resolve(data);
      },
      onError: reject,
    });
  });

const EditFileBindModal = ({
  fileBind,
  deviceId,
  onCancel,
  onSuccess,
}: EditFileBindModalProps) => {
  const intl = useIntl();
  const relayEnvironment = useRelayEnvironment();
  const inputRef = useRef<FileMountInputRef | null>(null);
  const submittingRef = useRef(false);

  const [isSubmitting, setIsSubmitting] = useState(false);
  const [errorFeedback, setErrorFeedback] = useState<string | null>(null);

  const [updateFileBindMutation] =
    useMutation<EditFileBindModal_updateFileBind_Mutation>(
      UPDATE_FILE_BIND_MUTATION,
    );

  const commitUpdateFileBind = useCallback(
    async (input: UpdateFileBindInput) => {
      const { updateFileBind } = await commitMutationAsync(
        updateFileBindMutation,
        { id: fileBind.id, input },
      );

      if (updateFileBind?.errors?.length) {
        throw new Error(formatErrors(updateFileBind.errors));
      }

      if (!updateFileBind?.result) {
        throw new Error(
          intl.formatMessage({
            id: "components.apps.deployments.edit-file-bind-modal.EditFileBindModal.updateError",
            defaultMessage: "Could not update the file bind, please try again.",
          }),
        );
      }
    },
    [fileBind.id, intl, updateFileBindMutation],
  );

  const handleSubmit = useCallback(
    async (e?: React.BaseSyntheticEvent) => {
      e?.preventDefault();
      if (isSubmitting || submittingRef.current) {
        return;
      }

      submittingRef.current = true;
      setErrorFeedback(null);
      setIsSubmitting(true);

      try {
        const result = await inputRef.current?.getFileBindSpec();
        if (!result) {
          return;
        }

        const permissions: Pick<
          UpdateFileBindInput,
          "fileMode" | "userId" | "groupId"
        > = {
          ...(result.spec.fileMode !== undefined && {
            fileMode: result.spec.fileMode,
          }),
          ...(result.spec.userId !== undefined && {
            userId: result.spec.userId,
          }),
          ...(result.spec.groupId !== undefined && {
            groupId: result.spec.groupId,
          }),
        };

        if (result.pendingUpload) {
          const {
            file,
            fileName,
            uncompressedFileSizeBytes,
            digest,
            encoding,
          } = result.pendingUpload;

          const uploadData =
            await fetchQuery<EditFileBindModal_getReplacementUpload_Query>(
              relayEnvironment,
              GET_REPLACEMENT_UPLOAD_QUERY,
              { id: fileBind.id },
              { fetchPolicy: "network-only" },
            ).toPromise();

          const replacementUpload = uploadData?.fileBind?.replacementUpload;
          if (!replacementUpload) {
            throw new Error(
              intl.formatMessage({
                id: "components.apps.deployments.edit-file-bind-modal.EditFileBindModal.uploadUrlError",
                defaultMessage: "Failed to request an upload URL.",
              }),
            );
          }

          const { uploadUrl, storageKey } = replacementUpload;

          const uploadResponse = await fetch(uploadUrl, {
            method: "PUT",
            body: file,
            headers: {
              "Content-Type": file.type || "application/octet-stream",
            },
          });

          if (!uploadResponse.ok) {
            throw new Error(
              intl.formatMessage(
                {
                  id: "components.apps.deployments.edit-file-bind-modal.EditFileBindModal.uploadFailedError",
                  defaultMessage:
                    "Failed to upload replacement file (HTTP {status}).",
                },
                { status: uploadResponse.status },
              ),
            );
          }

          await commitUpdateFileBind({
            storageKey,
            fileName,
            uncompressedFileSizeBytes,
            digest,
            encoding,
            ...permissions,
          });
        } else if (result.spec.fileId) {
          await commitUpdateFileBind({
            fileId: result.spec.fileId,
            ...permissions,
          });
        } else {
          throw new Error(
            intl.formatMessage({
              id: "components.apps.deployments.edit-file-bind-modal.EditFileBindModal.missingSourceError",
              defaultMessage:
                "Please upload a file or choose one from a repository.",
            }),
          );
        }

        onSuccess();
      } catch (err) {
        const message =
          err instanceof Error && err.message
            ? err.message
            : intl.formatMessage({
                id: "components.apps.deployments.edit-file-bind-modal.EditFileBindModal.updateError",
                defaultMessage:
                  "Could not update the file bind, please try again.",
              });

        setErrorFeedback(message);
      } finally {
        submittingRef.current = false;
        setIsSubmitting(false);
      }
    },
    [
      commitUpdateFileBind,
      fileBind.id,
      intl,
      isSubmitting,
      onSuccess,
      relayEnvironment,
    ],
  );

  return (
    <EditModal
      title={
        <FormattedMessage
          id="components.apps.deployments.edit-file-bind-modal.EditFileBindModal.title"
          defaultMessage="Edit File Bind"
        />
      }
      onCancel={onCancel}
      onSubmit={handleSubmit}
      isSubmitting={isSubmitting}
      size="lg"
    >
      <Alert
        show={!!errorFeedback}
        variant="danger"
        onClose={() => setErrorFeedback(null)}
        dismissible
      >
        {errorFeedback}
      </Alert>

      {fileBind.fileName && (
        <p className="text-body-secondary small mb-3">
          <FormattedMessage
            id="components.apps.deployments.edit-file-bind-modal.EditFileBindModal.currentFile"
            defaultMessage="Current file: {fileName}"
            values={{
              fileName: <strong>{fileBind.fileName}</strong>,
            }}
          />
        </p>
      )}

      <FileMountInput
        ref={inputRef}
        deviceId={deviceId}
        fileMountId={fileBind.fileMount.id}
        mountpoint={fileBind.fileMount.mountpoint}
        required
        allowedModes={ALLOWED_MODES}
        deferRepositoryDownload
        showHeaderBadges={false}
        defaultFileMode={fileBind.fileMode}
        defaultUserId={fileBind.userId}
        defaultGroupId={fileBind.groupId}
        disabled={isSubmitting}
        className="mb-0"
      />
    </EditModal>
  );
};

export default EditFileBindModal;
