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

import { describe, expect, it, vi } from "vitest";
import { screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

import { renderWithProviders } from "@/setupTests";
import CollapseItem from "./CollapseItem";

describe("CollapseItem", () => {
  it("renders title and children and calls onToggle when header is clicked", async () => {
    const onToggle = vi.fn();

    renderWithProviders(
      <CollapseItem title="Section header" open={true} onToggle={onToggle}>
        <div>Section body</div>
      </CollapseItem>,
    );

    const headerButton = screen.getByRole("button", { name: "Section header" });
    expect(headerButton).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByText("Section body")).toBeVisible();

    await userEvent.click(headerButton);
    expect(onToggle).toHaveBeenCalledTimes(1);
  });

  it("renders bottomContent between the header and collapsible body and keeps it visible when closed", async () => {
    const onToggle = vi.fn();
    const onExtraClick = vi.fn();

    const { rerender } = renderWithProviders(
      <CollapseItem
        title="Section header"
        open={true}
        onToggle={onToggle}
        bottomContent={
          <button type="button" onClick={onExtraClick}>
            Extra action
          </button>
        }
      >
        <div>Section body</div>
      </CollapseItem>,
    );

    const headerButton = screen.getByRole("button", { name: "Section header" });
    const extraButton = screen.getByRole("button", { name: "Extra action" });
    const body = screen.getByText("Section body");

    expect(
      headerButton.compareDocumentPosition(extraButton) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(
      extraButton.compareDocumentPosition(body) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();

    await userEvent.click(extraButton);
    expect(onExtraClick).toHaveBeenCalledTimes(1);
    expect(onToggle).not.toHaveBeenCalled();

    rerender(
      <CollapseItem
        title="Section header"
        open={false}
        onToggle={onToggle}
        bottomContent={
          <button type="button" onClick={onExtraClick}>
            Extra action
          </button>
        }
      >
        <div>Section body</div>
      </CollapseItem>,
    );

    expect(
      screen.getByRole("button", { name: "Section header" }),
    ).toHaveAttribute("aria-expanded", "false");
    expect(screen.getByRole("button", { name: "Extra action" })).toBeVisible();
  });
});
