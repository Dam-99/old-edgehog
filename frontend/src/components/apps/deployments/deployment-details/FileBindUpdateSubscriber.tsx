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

import { useMemo } from "react";
import { graphql, useSubscription } from "react-relay/hooks";
import type { GraphQLSubscriptionConfig } from "relay-runtime";

import type { FileBindUpdateSubscriber_fileBindUpdatesByFileBind_Subscription } from "@/api/__generated__/FileBindUpdateSubscriber_fileBindUpdatesByFileBind_Subscription.graphql";

const FILE_BIND_UPDATES_SUBSCRIPTION = graphql`
  subscription FileBindUpdateSubscriber_fileBindUpdatesByFileBind_Subscription(
    $fileBindId: ID!
  ) {
    fileBindUpdatesByFileBind(fileBindId: $fileBindId) {
      created {
        id
        status
        fileName
        errorMessage
        insertedAt
        updatedAt
      }
      updated {
        id
        status
        fileName
        errorMessage
        insertedAt
        updatedAt
        fileBind {
          id
          fileName
          fileMode
          userId
          groupId
          fileDownloadRequest {
            id
            fileName
          }
          deviceFile {
            id
            pathOnDevice
          }
        }
      }
    }
  }
`;

type FileBindUpdateSubscriberProps = {
  fileBindId: string;
};

const FileBindUpdateSubscriber = ({
  fileBindId,
}: FileBindUpdateSubscriberProps) => {
  const updatesConfig = useMemo<
    GraphQLSubscriptionConfig<FileBindUpdateSubscriber_fileBindUpdatesByFileBind_Subscription>
  >(
    () => ({
      subscription: FILE_BIND_UPDATES_SUBSCRIPTION,
      variables: { fileBindId },
      updater: (store) => {
        const rootField = store.getRootField("fileBindUpdatesByFileBind");
        const updateRecord =
          rootField?.getLinkedRecord("updated") ??
          rootField?.getLinkedRecord("created");

        if (!updateRecord) {
          return;
        }

        const fileBindRecord = store.get(fileBindId);
        if (!fileBindRecord) {
          return;
        }

        fileBindRecord.setLinkedRecord(updateRecord, "latestUpdate");
      },
    }),
    [fileBindId],
  );

  useSubscription(updatesConfig);

  return null;
};

export default FileBindUpdateSubscriber;
