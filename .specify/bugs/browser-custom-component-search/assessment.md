# Bug assessment — browser custom component recipe retrieval

- **Slug**: browser-custom-component-search
- **Created**: 2026-12-22
- **Source**: Ada #259 publication validation on the PR and main
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract

## Reproduction

Run the generated browser contract acceptance queries in
`Editor/WebUI/test/documentation.test.mjs`. For “create entity with custom
component”, the top result is the visionOS article's panel-loading section
instead of the Browser scene component instructions.

## Cause

The generated browser guide documents source-defined components, but its
section heading describes declaration and attachment mechanics without
identifying the entity authoring task. Search weights headings more than
mentions in body text, so the competing visionOS heading wins.

## Repair

Add a task-oriented recipe to the generated Browser scene component guide.
Describe the existing atomic project-edit workflow and link the existing
component declaration and scene attachment example. Retain the old section
anchor and use the existing bilingual acceptance check unchanged.
