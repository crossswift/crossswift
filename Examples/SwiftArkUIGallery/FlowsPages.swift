import SwiftArkUI

/// Tab 2 (`Flows`): Real multi-page HarmonyOS scenarios:
/// 1. Multi-level navigation (`Projects -> Release Detail -> Subtask`) via `ArkNavigation(showBack: true)`
/// 2. Validated Release Form (`ArkTextInput` inline `errorText`/`supportingText`/`enterKeyType`/`onSubmit`,
///    `ArkSelect`, `ArkDatePicker`, Compliance `ArkToggle`, native `showToast`)
/// 3. Interactive Queue + State Machine (`ArkRefresh` + `ArkSwipeRow` + `Loaded/Loading/Empty/Error`)
public enum FlowsPages {
  @ArkUIBuilder
  public static func tabContent(state: SwiftArkUIGalleryState, palette: ArkUIPalette) -> any ArkUIElement {
    let activeToast = state.toastTabIndex == 1 ? state.toastMessage : nil
    let activeToastRev = state.toastTabIndex == 1 ? state.toastRevision : 0

    switch state.flowsRoute {
    case .hub:
      ArkNavigation(
        title: "Flows",
        titleMode: .free,
        showBack: false,
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        flowsHub(state: state, palette: palette)
      }

    case .projects:
      ArkNavigation(
        title: "Projects",
        titleMode: .mini,
        showBack: true,
        onBack: { state.flowsRoute = .hub },
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        projectsListPage(state: state, palette: palette)
      }

    case .projectDetail(let projectId):
      let title = project(for: projectId, state: state)?.name ?? "Release Detail"
      ArkNavigation(
        title: title,
        titleMode: .mini,
        showBack: true,
        onBack: { state.flowsRoute = .projects },
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        projectDetailPage(projectId: projectId, state: state, palette: palette)
      }

    case .subtask(let projectId, let taskId):
      ArkNavigation(
        title: "Subtask Detail",
        titleMode: .mini,
        showBack: true,
        onBack: { state.flowsRoute = .projectDetail(projectId) },
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        subtaskDetailPage(projectId: projectId, taskId: taskId, state: state, palette: palette)
      }

    case .validatedForm:
      ArkNavigation(
        title: "Release Form",
        titleMode: .mini,
        showBack: true,
        onBack: { state.flowsRoute = .hub },
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        validatedReleaseFormPage(state: state, palette: palette)
      }

    case .queue:
      ArkNavigation(
        title: "Interactive Queue",
        titleMode: .mini,
        showBack: true,
        onBack: { state.flowsRoute = .hub },
        toastMessage: activeToast,
        toastRevision: activeToastRev
      ) {
        interactiveQueuePage(state: state, palette: palette)
      }
    }
  }

  // MARK: - Flows Hub

  @ArkUIBuilder
  private static func flowsHub(state: SwiftArkUIGalleryState, palette: ArkUIPalette) -> any ArkUIElement {
    ArkList(space: 12) {
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkRow(space: 12, alignItems: .center) {
            ArkStack(alignContent: .center) {
              PhosphorIcons.icon(
                PhosphorIcons.sync,
                size: 22,
                color: palette.brand,
                description: "Real Flows"
              )
            }
            .padding(10)
            .backgroundColor(palette.brandSoft)
            .borderRadius(12)

            ArkColumn(space: 2, alignItems: .start) {
              ArkText(
                "Multi-Page Workflows",
                fontSize: 16,
                fontWeight: .bold,
                fontColor: palette.fontPrimary
              )
              ArkText(
                "Nested stacks, validated forms & swipeable queues",
                fontSize: 12,
                fontColor: palette.fontSecondary
              )
            }
            .weight(1)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(14)
      }
      .key("flows-hero")

      ArkListItemGroup(header: "Interactive Scenarios", space: 10) {
        scenarioCard(
          key: "flow-card-projects",
          icon: PhosphorIcons.folder,
          title: "Release Projects Stack",
          subtitle: "3-level push: Projects -> Release Detail -> Subtask",
          badge: "3 Levels",
          palette: palette
        ) {
          state.flowsRoute = .projects
        }

        scenarioCard(
          key: "flow-card-form",
          icon: PhosphorIcons.checkCircle,
          title: "Validated Release Form",
          subtitle: "Inline errorText, supportingText, ArkSelect, ArkDatePicker & toast",
          badge: state.isFormValid ? "Valid" : "\(state.formErrorCount) Issue",
          palette: palette
        ) {
          state.flowsRoute = .validatedForm
        }

        scenarioCard(
          key: "flow-card-queue",
          icon: PhosphorIcons.sync,
          title: "Interactive Queue & States",
          subtitle: "ArkRefresh pull-to-refresh, ArkSwipeRow & Loaded/Loading/Empty/Error",
          badge: "\(state.queueItems.count) Tasks",
          palette: palette
        ) {
          state.flowsRoute = .queue
        }
      }
    }
    .padding(horizontal: 16, vertical: 8)
  }

  private static func scenarioCard(
    key: String,
    icon: String,
    title: String,
    subtitle: String,
    badge: String,
    palette: ArkUIPalette,
    onTap: @escaping () -> Void
  ) -> any ArkUIElement {
    ArkListItem {
      ArkCard(variant: .elevated, cornerRadius: 16, onClick: onTap) {
        ArkRow(space: 12, alignItems: .center) {
          ArkStack(alignContent: .center) {
            PhosphorIcons.icon(icon, size: 22, color: palette.brand, description: title)
          }
          .padding(10)
          .backgroundColor(palette.brandSoft)
          .borderRadius(12)

          ArkColumn(space: 3, alignItems: .start) {
            ArkText(title, fontSize: 15, fontWeight: .bold, fontColor: palette.fontPrimary)
            ArkText(subtitle, fontSize: 12, fontColor: palette.fontSecondary, maxLines: 2)
          }
          .weight(1)

          ArkColumn(space: 4, alignItems: .end) {
            ArkText(
              badge,
              fontSize: 11,
              fontWeight: .bold,
              fontColor: palette.fontEmphasize
            )
            .padding(horizontal: 8, vertical: 3)
            .backgroundColor(palette.brandSoft)
            .borderRadius(999)

            PhosphorIcons.icon(
              PhosphorIcons.chevronRight,
              size: 16,
              color: palette.fontTertiary,
              description: "Open"
            )
          }
        }
        .widthPercent(100)
      }
      .widthPercent(100)
      .padding(14)
    }
    .key(key)
  }

  // MARK: - Scenario 1: Multi-Level Projects Stack

  private static func project(for id: String, state: SwiftArkUIGalleryState) -> ReleaseProject? {
    for item in state.projects where item.id == id {
      return item
    }
    return nil
  }

  @ArkUIBuilder
  private static func projectsListPage(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkList(space: 10) {
      ArkListItem {
        ArkText(
          "Flows / Projects (Level 1 of 3)",
          fontSize: 12,
          fontWeight: .medium,
          fontColor: palette.fontSecondary
        )
        .padding(horizontal: 4, vertical: 2)
      }
      .key("projects-crumb")

      ArkUIGroup(
        state.projects.map { proj in
          ArkListItem {
            ArkCard(
              variant: .elevated,
              cornerRadius: 16,
              onClick: {
                state.flowsRoute = .projectDetail(proj.id)
              }
            ) {
              ArkColumn(space: 8, alignItems: .start) {
                ArkRow(space: 8, alignItems: .center) {
                  ArkText(proj.name, fontSize: 15, fontWeight: .bold, fontColor: palette.fontPrimary)
                    .weight(1)
                  ArkText(
                    proj.targetVersion,
                    fontSize: 12,
                    fontWeight: .bold,
                    fontColor: palette.fontEmphasize
                  )
                  .padding(horizontal: 8, vertical: 3)
                  .backgroundColor(palette.brandSoft)
                  .borderRadius(999)
                }
                .widthPercent(100)

                ArkText(proj.summary, fontSize: 12, fontColor: palette.fontSecondary, maxLines: 2)

                ArkProgress(
                  value: Double(proj.completionPercent),
                  total: 100,
                  type: .linear,
                  color: palette.brand
                )
                .widthPercent(100)

                ArkRow(space: 8, alignItems: .center) {
                  ArkText(proj.codename, fontSize: 11, fontColor: palette.fontTertiary)
                    .weight(1)
                  ArkText(
                    "\(proj.completionPercent)% complete • \(proj.subtasks.count) subtasks",
                    fontSize: 11,
                    fontWeight: .medium,
                    fontColor: palette.fontSecondary
                  )
                }
                .widthPercent(100)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(14)
          }
          .key("proj-\(proj.id)")
        }
      )
    }
    .padding(horizontal: 16, vertical: 8)
  }

  @ArkUIBuilder
  private static func projectDetailPage(
    projectId: String,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    if let proj = project(for: projectId, state: state) {
      ArkList(space: 10) {
        ArkListItem {
          ArkText(
            "Flows / Projects / \(proj.targetVersion) (Level 2 of 3)",
            fontSize: 12,
            fontWeight: .medium,
            fontColor: palette.fontSecondary
          )
          .padding(horizontal: 4, vertical: 2)
        }
        .key("proj-detail-crumb")

        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 8, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(proj.codename, fontSize: 13, fontWeight: .bold, fontColor: palette.fontEmphasize)
                  .weight(1)
                ArkText("\(proj.completionPercent)%", fontSize: 14, fontWeight: .bold, fontColor: palette.brand)
              }
              .widthPercent(100)

              ArkText(proj.summary, fontSize: 13, fontColor: palette.fontPrimary)
              ArkProgress(value: Double(proj.completionPercent), total: 100, type: .capsule, color: palette.brand)
                .widthPercent(100)
                .height(10)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("proj-detail-summary")

        ArkListItemGroup(header: "Release Subtasks (Tap to Inspect)", space: 8) {
          ArkUIGroup(
            proj.subtasks.map { task in
              ArkListItem(
                title: task.title,
                subtitle: "Owner: \(task.owner) • \(task.completed ? "Completed" : "In Progress")",
                modifier: .empty
                  .backgroundColor(palette.compBackgroundPrimary)
                  .borderRadius(14)
                  .onClick {
                    state.flowsRoute = .subtask(projectId: projectId, taskId: task.id)
                  },
                leading: {
                  PhosphorIcons.icon(
                    task.completed ? PhosphorIcons.checkCircle : PhosphorIcons.sync,
                    size: 20,
                    color: task.completed ? palette.confirm : palette.brand,
                    description: task.title
                  )
                },
                trailing: {
                  PhosphorIcons.icon(
                    PhosphorIcons.chevronRight,
                    size: 16,
                    color: palette.fontTertiary,
                    description: "Subtask"
                  )
                }
              )
              .key("subtask-row-\(task.id)")
            }
          )
        }
      }
      .padding(horizontal: 16, vertical: 8)
    } else {
      ArkText("Project not found", fontSize: 14, fontColor: palette.alert).padding(16)
    }
  }

  @ArkUIBuilder
  private static func subtaskDetailPage(
    projectId: String,
    taskId: String,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    if let projIndex = state.projects.firstIndex(where: { $0.id == projectId }),
       let taskIndex = state.projects[projIndex].subtasks.firstIndex(where: { $0.id == taskId }) {
      let proj = state.projects[projIndex]
      let task = proj.subtasks[taskIndex]

      ArkList(space: 12) {
        ArkListItem {
          ArkText(
            "Projects / \(proj.targetVersion) / Subtask (Level 3 of 3)",
            fontSize: 12,
            fontWeight: .medium,
            fontColor: palette.fontSecondary
          )
          .padding(horizontal: 4, vertical: 2)
        }
        .key("subtask-crumb")

        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(task.title, fontSize: 16, fontWeight: .bold, fontColor: palette.fontPrimary)
                  .weight(1)
                ArkText(
                  task.completed ? "Done" : "Open",
                  fontSize: 12,
                  fontWeight: .bold,
                  fontColor: task.completed ? palette.onConfirm : palette.fontOnPrimary
                )
                .padding(horizontal: 10, vertical: 4)
                .backgroundColor(task.completed ? palette.confirm : palette.brand)
                .borderRadius(999)
              }
              .widthPercent(100)

              ArkText("Owner: \(task.owner)", fontSize: 13, fontWeight: .medium, fontColor: palette.fontEmphasize)
              ArkText(task.notes, fontSize: 13, fontColor: palette.fontSecondary)

              ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

              ArkRow(space: 10, alignItems: .center) {
                ArkText("Mark Subtask Verified", fontSize: 14, fontWeight: .medium, fontColor: palette.fontPrimary)
                  .weight(1)
                ArkToggle(isOn: task.completed, type: .switch) { isOn in
                  state.projects[projIndex].subtasks[taskIndex].completed = isOn
                  state.showToast(isOn ? "Subtask marked complete" : "Subtask reopened")
                }
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("subtask-card")
      }
      .padding(horizontal: 16, vertical: 8)
    } else {
      ArkText("Subtask not found", fontSize: 14, fontColor: palette.alert).padding(16)
    }
  }

  // MARK: - Scenario 2: Validated Release Form

  @ArkUIBuilder
  private static func validatedReleaseFormPage(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let priorities = ["P0 Critical", "P1 High", "P2 Normal", "P3 Low"]
    let hasErrors = state.formShowValidation && !state.isFormValid

    ArkList(space: 10) {
      // Live Validation Banner
      ArkListItem {
        ArkRow(space: 10, alignItems: .center) {
          PhosphorIcons.icon(
            hasErrors ? PhosphorIcons.info : PhosphorIcons.checkCircle,
            size: 18,
            color: hasErrors ? palette.alert : palette.confirm,
            description: "Validation Status"
          )
          ArkColumn(space: 1, alignItems: .start) {
            ArkText(
              hasErrors
                ? "\(state.formErrorCount) Validation Issue\(state.formErrorCount == 1 ? "" : "s") Found"
                : "Ready for HarmonyOS Release",
              fontSize: 13,
              fontWeight: .bold,
              fontColor: hasErrors ? palette.alert : palette.confirm
            )
            ArkText(
              state.formLastStatus,
              fontSize: 12,
              fontColor: palette.fontSecondary,
              maxLines: 1
            )
          }
          .weight(1)
        }
        .widthPercent(100)
        .padding(12)
        .backgroundColor(hasErrors ? palette.alertSoft : palette.confirmSoft)
        .borderRadius(14)
        .border(width: 1, color: hasErrors ? palette.alert : palette.confirm)
      }
      .key("form-banner")

      // Inputs Card (`errorText`, `supportingText`, `enterKeyType`, `onSubmit`)
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 10, alignItems: .start) {
            ArkText(
              "Release Metadata",
              fontSize: 14,
              fontWeight: .bold,
              fontColor: palette.fontPrimary
            )

            ArkColumn(space: 4, alignItems: .start) {
              ArkText("Release Title", fontSize: 12, fontWeight: .medium, fontColor: palette.fontSecondary)
              ArkTextInput(
                text: state.formReleaseTitle,
                placeholder: "e.g. HarmonyOS 6.0 Design Kit",
                errorText: state.formTitleError,
                supportingText: "Shown in AppGallery release notes",
                enterKeyType: .next,
                onChange: { val in
                  state.formReleaseTitle = val
                },
                onSubmit: { _ in
                  state.formShowValidation = true
                }
              )
              .widthPercent(100)
            }
            .widthPercent(100)

            ArkColumn(space: 4, alignItems: .start) {
              ArkText("SemVer Tag", fontSize: 12, fontWeight: .medium, fontColor: palette.fontSecondary)
              ArkTextInput(
                text: state.formVersionTag,
                placeholder: "v2.6.0",
                errorText: state.formVersionError,
                supportingText: "Semantic tag format starting with 'v'",
                enterKeyType: .next,
                onChange: { val in
                  state.formVersionTag = val
                },
                onSubmit: { _ in
                  state.formShowValidation = true
                }
              )
              .widthPercent(100)
            }
            .widthPercent(100)

            ArkColumn(space: 4, alignItems: .start) {
              ArkText("Release Owner Email", fontSize: 12, fontWeight: .medium, fontColor: palette.fontSecondary)
              ArkTextInput(
                text: state.formOwnerEmail,
                placeholder: "release@crossswift.dev",
                errorText: state.formEmailError,
                supportingText: "Receives HAP signing & publish alerts",
                enterKeyType: .done,
                onChange: { val in
                  state.formOwnerEmail = val
                },
                onSubmit: { _ in
                  submitReleaseForm(state: state)
                }
              )
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(14)
      }
      .key("form-inputs")

      // Priority (`ArkSelect`), Target Ship Date (`ArkDatePicker`) & Compliance (`ArkToggle`)
      ArkListItem {
        ArkCard(variant: .elevated, cornerRadius: 16) {
          ArkColumn(space: 10, alignItems: .start) {
            ArkRow(space: 10, alignItems: .center) {
              ArkColumn(space: 1, alignItems: .start) {
                ArkText("Release Priority", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                ArkText("ArkSelect native dropdown", fontSize: 11, fontColor: palette.fontSecondary)
              }
              .weight(1)

              ArkSelect(
                options: priorities,
                selectedIndex: state.formPriorityIndex,
                placeholder: "Priority"
              ) { idx in
                state.formPriorityIndex = idx
              }
            }
            .widthPercent(100)

            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

            ArkRow(space: 8, alignItems: .center) {
              ArkText("Target Ship Date", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                .weight(1)
              ArkText(
                SwiftArkUIGalleryState.formatISODate(epochSeconds: state.formShipDateEpoch),
                fontSize: 12,
                fontWeight: .bold,
                fontColor: palette.fontEmphasize
              )
              .padding(horizontal: 8, vertical: 3)
              .backgroundColor(palette.brandSoft)
              .borderRadius(999)
            }
            .widthPercent(100)

            ArkDatePicker(epochSeconds: state.formShipDateEpoch) { epoch in
              state.formShipDateEpoch = epoch
            }
            .widthPercent(100)
            .height(114)

            ArkDivider(vertical: false, strokeWidth: 1, color: palette.compDivider)

            ArkRow(space: 10, alignItems: .center) {
              ArkColumn(space: 1, alignItems: .start) {
                ArkText("Compliance Sign-off", fontSize: 13, fontWeight: .bold, fontColor: palette.fontPrimary)
                ArkText(
                  state.formComplianceApproved ? "API 26 strict ArkTS verified" : "Required before release submit",
                  fontSize: 11,
                  fontColor: state.formComplianceApproved ? palette.fontSecondary : palette.alert
                )
              }
              .weight(1)

              ArkToggle(isOn: state.formComplianceApproved, type: .switch) { isOn in
                state.formComplianceApproved = isOn
              }
            }
            .widthPercent(100)
          }
          .widthPercent(100)
        }
        .widthPercent(100)
        .padding(14)
      }
      .key("form-pickers")

      // Primary Submit CTA & Quick Valid Fill
      ArkListItem {
        ArkRow(space: 10, alignItems: .center) {
          ArkButton("Fill Valid", type: .capsule, buttonStyle: .normal) {
            state.formReleaseTitle = "HarmonyOS 6.0 Design Kit"
            state.formVersionTag = "v2.6.0"
            state.formOwnerEmail = "release@crossswift.dev"
            state.formComplianceApproved = true
            state.formShowValidation = true
            state.formLastStatus = "All fields valid — ready to submit"
          }
          .height(42)

          ArkButton("Submit Release", type: .capsule, buttonStyle: .emphasized) {
            submitReleaseForm(state: state)
          }
          .weight(1)
          .height(42)
        }
        .widthPercent(100)
      }
      .key("form-actions")
    }
    .padding(horizontal: 16, vertical: 8)
  }

  private static func submitReleaseForm(state: SwiftArkUIGalleryState) {
    state.formShowValidation = true
    if state.isFormValid {
      state.formSubmissionCount += 1
      let msg = "Submitted \(state.formVersionTag) (#\(state.formSubmissionCount))"
      state.formLastStatus = msg
      state.showToast(msg)
    } else {
      let msg = "Fix \(state.formErrorCount) validation issue(s)"
      state.formLastStatus = msg
      state.showToast(msg)
    }
  }

  // MARK: - Scenario 3: Interactive Queue + State Machine (`ArkRefresh` + `ArkSwipeRow`)

  @ArkUIBuilder
  private static func interactiveQueuePage(
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    let pinnedItems = state.queueItems.filter { $0.pinned }
    let activeItems = state.queueItems.filter { !$0.pinned }

    ArkRefresh(
      isRefreshing: state.queueIsRefreshing,
      onRefresh: {
        state.queueRefreshCount += 1
        state.queueIsRefreshing = false
        state.queueStateIndex = 0
        state.queueStatusBanner = "Refreshed #\(state.queueRefreshCount) • \(state.queueItems.count) active items"
        state.showToast("Queue refreshed (#\(state.queueRefreshCount))")
      }
    ) {
      ArkList(space: 10) {
        // State Machine Switcher & Refresh Summary
        ArkListItem {
          ArkCard(variant: .elevated, cornerRadius: 16) {
            ArkColumn(space: 10, alignItems: .start) {
              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  "Queue State Machine",
                  fontSize: 14,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                .weight(1)

                ArkText(
                  "Sync #\(state.queueRefreshCount)",
                  fontSize: 11,
                  fontWeight: .bold,
                  fontColor: palette.fontEmphasize
                )
                .padding(horizontal: 8, vertical: 3)
                .backgroundColor(palette.brandSoft)
                .borderRadius(999)
              }
              .widthPercent(100)

              ArkSegmentButton(
                options: ["Loaded", "Loading", "Empty", "Error"],
                selectedIndex: state.queueStateIndex
              ) { idx in
                state.queueStateIndex = idx
              }
              .widthPercent(100)

              ArkRow(space: 8, alignItems: .center) {
                ArkText(
                  state.queueStatusBanner,
                  fontSize: 12,
                  fontColor: palette.fontSecondary,
                  maxLines: 1
                )
                .weight(1)

                ArkButton("Sync", type: .capsule, buttonStyle: .textual) {
                  state.queueRefreshCount += 1
                  state.queueStateIndex = 0
                  if state.queueItems.isEmpty {
                    state.queueItems = SwiftArkUIGalleryState.defaultQueueItems()
                  }
                  state.queueStatusBanner = "Synced #\(state.queueRefreshCount) • Swipe rows for Pin/Archive"
                  state.showToast("Queue synced (#\(state.queueRefreshCount))")
                }
                .height(30)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
          }
          .widthPercent(100)
          .padding(14)
        }
        .key("queue-controls")

        if state.queueStateIndex == 1 {
          // Loading State
          ArkListItem {
            ArkCard(variant: .elevated, cornerRadius: 16) {
              ArkColumn(space: 12, alignItems: .center) {
                ArkLoadingProgress(color: palette.brand, enableLoading: true)
                  .height(44)
                ArkText(
                  "Syncing HarmonyOS Release Queue...",
                  fontSize: 15,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                ArkText(
                  "Fetching Stage HAP verification status and device telemetry.",
                  fontSize: 12,
                  fontColor: palette.fontSecondary
                )
                ArkProgress(value: 62, total: 100, type: .linear, color: palette.brand)
                  .widthPercent(100)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(20)
          }
          .key("queue-state-loading")
        } else if state.queueStateIndex == 2 || (state.queueStateIndex == 0 && state.queueItems.isEmpty) {
          // Empty State
          ArkListItem {
            ArkCard(variant: .elevated, cornerRadius: 16) {
              ArkColumn(space: 12, alignItems: .center) {
                ArkStack(alignContent: .center) {
                  PhosphorIcons.icon(
                    PhosphorIcons.folder,
                    size: 32,
                    color: palette.brand,
                    description: "Empty Queue"
                  )
                }
                .padding(14)
                .backgroundColor(palette.brandSoft)
                .borderRadius(16)

                ArkText(
                  "Queue Cleared",
                  fontSize: 16,
                  fontWeight: .bold,
                  fontColor: palette.fontPrimary
                )
                ArkText(
                  "All HarmonyOS release tasks have been archived. Restore defaults to test ArkSwipeRow actions.",
                  fontSize: 12,
                  fontColor: palette.fontSecondary
                )
                ArkButton("Restore Sample Tasks", type: .capsule, buttonStyle: .emphasized) {
                  state.queueItems = SwiftArkUIGalleryState.defaultQueueItems()
                  state.queueStateIndex = 0
                  state.queueStatusBanner = "Restored \(state.queueItems.count) release tasks"
                  state.showToast("Sample tasks restored")
                }
                .height(38)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(20)
          }
          .key("queue-state-empty")
        } else if state.queueStateIndex == 3 {
          // Error State
          ArkListItem {
            ArkCard(variant: .outlined, cornerRadius: 16) {
              ArkColumn(space: 12, alignItems: .center) {
                ArkStack(alignContent: .center) {
                  PhosphorIcons.icon(
                    PhosphorIcons.info,
                    size: 32,
                    color: palette.alert,
                    description: "Sync Error"
                  )
                }
                .padding(14)
                .backgroundColor(palette.alertSoft)
                .borderRadius(16)

                ArkText(
                  "Sync Connection Interrupted",
                  fontSize: 16,
                  fontWeight: .bold,
                  fontColor: palette.alert
                )
                ArkText(
                  "Emulator telemetry endpoint timed out after 5s. Retry to resume live queue updates.",
                  fontSize: 12,
                  fontColor: palette.fontSecondary
                )
                ArkButton("Retry Sync", type: .capsule, buttonStyle: .emphasized) {
                  state.queueRefreshCount += 1
                  state.queueStateIndex = 0
                  state.queueStatusBanner = "Recovered on retry #\(state.queueRefreshCount)"
                  state.showToast("Sync recovered")
                }
                .height(38)
              }
              .widthPercent(100)
            }
            .widthPercent(100)
            .padding(20)
            .border(width: 1, color: palette.alert)
          }
          .key("queue-state-error")
        } else {
          // Loaded State with Pinned & Active `ArkSwipeRow` groups
          if !pinnedItems.isEmpty {
            ArkListItemGroup(header: "Pinned Queue (Swipe Left / Right)", space: 8) {
              ArkUIGroup(
                pinnedItems.map { item in
                  queueSwipeRow(item: item, state: state, palette: palette)
                }
              )
            }
            .key("queue-group-pinned")
          }

          if !activeItems.isEmpty {
            ArkListItemGroup(header: "Workspace Queue", space: 8) {
              ArkUIGroup(
                activeItems.map { item in
                  queueSwipeRow(item: item, state: state, palette: palette)
                }
              )
            }
            .key("queue-group-active")
          }
        }
      }
      .padding(horizontal: 16, vertical: 8)
    }
  }

  private static func queueSwipeRow(
    item: QueueItem,
    state: SwiftArkUIGalleryState,
    palette: ArkUIPalette
  ) -> any ArkUIElement {
    ArkSwipeRow(
      startLabel: item.pinned ? "Unpin" : "Pin",
      endLabel: "Archive",
      startColor: palette.brand,
      endColor: palette.alert,
      onStartAction: {
        if let idx = state.queueItems.firstIndex(where: { $0.id == item.id }) {
          state.queueItems[idx].pinned.toggle()
          let pinned = state.queueItems[idx].pinned
          state.queueStatusBanner = pinned ? "Pinned: \(item.title)" : "Unpinned: \(item.title)"
          state.showToast(pinned ? "Pinned task" : "Unpinned task")
        }
      },
      onEndAction: {
        state.queueItems.removeAll(where: { $0.id == item.id })
        state.queueStatusBanner = "Archived: \(item.title)"
        state.showToast("Archived \(item.title)")
      }
    ) {
        ArkListItem(
          title: item.title,
          subtitle: item.detail,
          modifier: .empty
            .backgroundColor(palette.compBackgroundPrimary)
            .borderRadius(14)
            .height(72),
          leading: {
            ArkStack(alignContent: .center) {
              PhosphorIcons.icon(
                item.pinned ? PhosphorIcons.star : PhosphorIcons.checkCircle,
                size: 18,
                color: item.pinned ? palette.brand : palette.confirm,
                description: item.title
              )
            }
            .padding(8)
            .backgroundColor(item.pinned ? palette.brandSoft : palette.confirmSoft)
            .borderRadius(10)
          },
          trailing: {
            ArkText(
              item.priority,
              fontSize: 11,
              fontWeight: .bold,
              fontColor: item.priority == "P0" ? palette.alert : palette.fontEmphasize
            )
            .padding(horizontal: 8, vertical: 3)
            .backgroundColor(item.priority == "P0" ? palette.alertSoft : palette.brandSoft)
            .borderRadius(999)
          }
        )
    }
    .height(72)
    .key("swipe-\(item.id)")
  }
}
