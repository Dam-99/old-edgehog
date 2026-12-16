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

import CreateImagePolicy from "@/forms/CreateImagePolicy";
import { renderWithProviders } from "@/setupTests";

describe("CreateImagePolicy form", () => {
  it("submits a REJECT image policy without requiring a public key", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    renderWithProviders(
      <CreateImagePolicy publicKeyOptions={[]} onSubmit={onSubmit} />,
    );

    await user.type(
      screen.getByLabelText("Repository Scope"),
      "docker.io/library",
    );
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).toHaveBeenCalledWith(
        { repository: "docker.io/library", type: "REJECT", publicKeyId: null },
        expect.anything(),
      );
    });
  });

  it("submits a SIGNED_BY image policy referencing a key fingerprint option", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();
    const fingerprint = "a".repeat(64);

    renderWithProviders(
      <CreateImagePolicy
        publicKeyOptions={[{ value: "pk-1", label: fingerprint }]}
        onSubmit={onSubmit}
      />,
    );

    await user.type(
      screen.getByLabelText("Repository Scope"),
      "quay.io/my-org",
    );
    await user.click(screen.getByLabelText("Policy Type"));
    await user.click(screen.getByText("Signed by"));
    await user.click(screen.getByLabelText("Public Key"));
    await user.click(screen.getByText(fingerprint));
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).toHaveBeenCalledWith(
        {
          repository: "quay.io/my-org",
          type: "SIGNED_BY",
          publicKeyId: "pk-1",
        },
        expect.anything(),
      );
    });
  });

  it("blocks submission for invalid repository scope", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    renderWithProviders(
      <CreateImagePolicy publicKeyOptions={[]} onSubmit={onSubmit} />,
    );

    await user.type(
      screen.getByLabelText("Repository Scope"),
      "https://docker.io/app:latest",
    );
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).not.toHaveBeenCalled();
    });
  });
});
