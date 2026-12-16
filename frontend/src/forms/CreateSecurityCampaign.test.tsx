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

import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import CreateSecurityCampaign from "@/forms/CreateSecurityCampaign";
import { renderWithProviders } from "@/setupTests";

describe("CreateSecurityCampaign form", () => {
  it("filters PEM-less device keys out of PUBLIC_KEY_ADD and includes them in PUBLIC_KEY_UNSET", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    const cloudFp = "a".repeat(64);
    const deviceFp = "b".repeat(64);

    renderWithProviders(
      <CreateSecurityCampaign
        publicKeyAddOptions={[{ value: "pk-cloud", label: cloudFp }]}
        publicKeyUnsetOptions={[
          { value: "pk-cloud", label: cloudFp },
          { value: "pk-device", label: deviceFp },
        ]}
        imagePolicyOptions={[]}
        channelOptions={[]}
        onSubmit={onSubmit}
      />,
    );

    // PUBLIC_KEY_ADD excludes device-reported key without PEM
    await user.click(screen.getByLabelText("Public Key"));
    expect(screen.getByText(cloudFp)).toBeInTheDocument();
    expect(screen.queryByText(deviceFp)).not.toBeInTheDocument();

    // Switch to PUBLIC_KEY_UNSET -> device key is now selectable
    await user.click(screen.getByLabelText("Operation"));
    await user.click(screen.getByText("Public Key — Unset"));

    await user.click(screen.getByLabelText("Public Key"));
    await user.click(screen.getByText(deviceFp));

    // Switching back to PUBLIC_KEY_ADD clears the PEM-less publicKeyId
    await user.click(screen.getByLabelText("Operation"));
    await user.click(screen.getByText("Public Key — Add"));
    expect(screen.queryByText(deviceFp)).not.toBeInTheDocument();

    await user.type(screen.getByLabelText("Campaign Name"), "Rollout Key");
    await user.click(screen.getByRole("button", { name: "Create" }));

    // Cleared publicKeyId blocks PUBLIC_KEY_ADD submission until a PEM key is chosen
    await waitFor(() => {
      expect(onSubmit).not.toHaveBeenCalled();
    });
  });
});
