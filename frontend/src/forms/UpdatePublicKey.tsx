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

import { zodResolver } from "@hookform/resolvers/zod";
import { useMemo, useState } from "react";
import { useForm } from "react-hook-form";
import { FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type { UpdatePublicKey_publicKey_Fragment$key } from "@/api/__generated__/UpdatePublicKey_publicKey_Fragment.graphql";

import ResourceSyncBadge from "@/components/security/resource-sync-badge/ResourceSyncBadge";
import Button from "@/components/ui/button/Button";
import Form from "@/components/ui/form/Form";
import { FormRow } from "@/components/ui/form-row/FormRow";
import FormValue from "@/components/ui/form-value/FormValue";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import FormFeedback from "@/forms/FormFeedback";
import {
  type PublicKeyUpdateFormData,
  publicKeyUpdateSchema,
} from "@/forms/validation";

const PUBLIC_KEY_FRAGMENT = graphql`
  fragment UpdatePublicKey_publicKey_Fragment on PublicKey {
    id
    label
    fingerprint
    pem
    inDeletion
    hasActiveCampaign
  }
`;

interface Props {
  publicKeyRef: UpdatePublicKey_publicKey_Fragment$key;
  isLoading?: boolean;
  hasReferencingPolicies?: boolean;
  onSubmit: (data: PublicKeyUpdateFormData, onSuccess?: () => void) => void;
  onDelete: () => void;
}

const UpdatePublicKeyForm = ({
  publicKeyRef,
  isLoading = false,
  hasReferencingPolicies = false,
  onSubmit,
  onDelete,
}: Props) => {
  const { label, fingerprint, pem, inDeletion, hasActiveCampaign } =
    useFragment(PUBLIC_KEY_FRAGMENT, publicKeyRef);

  const defaultValues = useMemo<PublicKeyUpdateFormData>(
    () => ({
      label: label ?? "",
    }),
    [label],
  );

  const {
    register,
    reset,
    handleSubmit,
    formState: { errors, isDirty },
  } = useForm<PublicKeyUpdateFormData>({
    mode: "onTouched",
    defaultValues,
    resolver: zodResolver(publicKeyUpdateSchema),
  });

  const [prevDefaultValues, setPrevDefaultValues] = useState(defaultValues);
  if (prevDefaultValues !== defaultValues) {
    reset(defaultValues);
    setPrevDefaultValues(defaultValues);
  }

  const handleFormSubmit = (data: PublicKeyUpdateFormData) => {
    onSubmit(data, () => {
      reset(data);
    });
  };

  const isEditLocked = inDeletion || hasActiveCampaign;
  const canSubmit = !isLoading && !isEditLocked && isDirty;
  const canReset = !isLoading && !isEditLocked && isDirty;
  const canDelete = !isLoading && !hasActiveCampaign && !hasReferencingPolicies;

  return (
    <form onSubmit={handleSubmit(handleFormSubmit)} autoComplete="off">
      <Stack gap={3}>
        <FormRow
          id="public-key-form-status"
          label={
            <FormattedMessage
              id="forms.UpdatePublicKey.statusLabel"
              defaultMessage="Status"
            />
          }
        >
          <FormValue>
            <ResourceSyncBadge
              inDeletion={inDeletion}
              hasActiveCampaign={hasActiveCampaign}
            />
          </FormValue>
        </FormRow>

        <FormRow
          id="public-key-form-label"
          label={
            <FormattedMessage
              id="forms.UpdatePublicKey.labelLabel"
              defaultMessage="Label"
            />
          }
        >
          <Form.Control
            {...register("label")}
            disabled={isEditLocked}
            isInvalid={!!errors.label}
          />
          <FormFeedback feedback={errors.label?.message} />
        </FormRow>

        <FormRow
          id="public-key-form-fingerprint"
          label={
            <FormattedMessage
              id="forms.UpdatePublicKey.fingerprintLabel"
              defaultMessage="Fingerprint"
            />
          }
        >
          <FormValue>
            <code className="text-break">{fingerprint}</code>
          </FormValue>
        </FormRow>

        <FormRow
          id="public-key-form-pem"
          label={
            <FormattedMessage
              id="forms.UpdatePublicKey.pemLabel"
              defaultMessage="X.509 Certificate (PEM)"
            />
          }
        >
          {pem != null ? (
            <pre
              className="bg-light border rounded p-3 mb-0 font-monospace small"
              style={{ maxHeight: "14rem", overflowY: "auto" }}
            >
              {pem}
            </pre>
          ) : (
            <FormValue>
              <span className="text-muted fst-italic">
                <FormattedMessage
                  id="forms.UpdatePublicKey.pemUnavailable"
                  defaultMessage="Not available (reported by device)"
                />
              </span>
            </FormValue>
          )}
        </FormRow>

        {hasReferencingPolicies && (
          <div className="text-muted small text-end">
            <FormattedMessage
              id="forms.UpdatePublicKey.referencedByPoliciesHint"
              defaultMessage="Remove or update all referencing image policies before deleting this public key."
            />
          </div>
        )}

        <Stack
          direction="horizontal"
          gap={3}
          className="justify-content-end align-items-center"
        >
          <Button variant="primary" type="submit" disabled={!canSubmit}>
            {isLoading && <Spinner size="sm" className="me-2" />}
            <FormattedMessage
              id="forms.UpdatePublicKey.submitButton"
              defaultMessage="Update"
            />
          </Button>
          <Button
            variant="secondary"
            type="button"
            disabled={!canReset}
            onClick={() => reset()}
          >
            <FormattedMessage
              id="forms.UpdatePublicKey.resetButton"
              defaultMessage="Reset"
            />
          </Button>
          <Button
            variant="danger"
            type="button"
            disabled={!canDelete}
            onClick={onDelete}
          >
            {inDeletion ? (
              <FormattedMessage
                id="forms.UpdatePublicKey.retryDeleteButton"
                defaultMessage="Retry Deletion"
              />
            ) : (
              <FormattedMessage
                id="forms.UpdatePublicKey.deleteButton"
                defaultMessage="Delete"
              />
            )}
          </Button>
        </Stack>
      </Stack>
    </form>
  );
};

export default UpdatePublicKeyForm;
