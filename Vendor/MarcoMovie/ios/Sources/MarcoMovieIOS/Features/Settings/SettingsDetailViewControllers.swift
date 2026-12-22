// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Complete Functional Settings Detail View Controllers (All 10 Categories Upgraded)

import AuthenticationServices
import MarcoIOSCore
import UIKit
import UniformTypeIdentifiers

// MARK: - Shared Settings Table Base

public class MarcoBaseSettingsTableController: UITableViewController {
    public let store: AppStateStore

    public init(pageTitle: String, store: AppStateStore = .shared) {
        self.store = store
        super.init(style: .insetGrouped)
        self.title = pageTitle
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = MarcoColors.canvasBackground
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        tableView.contentInset.bottom = 24
        tableView.verticalScrollIndicatorInsets.bottom = 24
        navigationItem.largeTitleDisplayMode = .never
    }

    private static var settingsRowTitleFont: UIFont {
        let base = UIFont.systemFont(ofSize: 15, weight: .medium)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: 21)
    }

    func makeValueCell(title: String, detail: String? = nil, accessory: UITableViewCell.AccessoryType = .none) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = MarcoColors.cardSurface
        cell.preservesSuperviewLayoutMargins = false
        cell.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        cell.contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        cell.textLabel?.text = title
        cell.textLabel?.font = Self.settingsRowTitleFont
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.detailTextLabel?.text = detail
        cell.detailTextLabel?.font = MarcoTypography.monospacedDigits(size: 13.5, weight: .regular, textStyle: .footnote)
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        cell.accessoryType = accessory
        return cell
    }

    func makeSubtitleCell(title: String, subtitle: String, accessory: UITableViewCell.AccessoryType = .none) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = MarcoColors.cardSurface
        cell.preservesSuperviewLayoutMargins = false
        cell.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        cell.contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        cell.textLabel?.text = title
        cell.textLabel?.font = Self.settingsRowTitleFont
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.detailTextLabel?.text = subtitle
        cell.detailTextLabel?.font = MarcoTypography.cardSubtitle
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        cell.detailTextLabel?.numberOfLines = 0
        cell.accessoryType = accessory
        return cell
    }

    func makeToggleCell(title: String, subtitle: String? = nil, isOn: Bool, onChange: @escaping (Bool) -> Void) -> UITableViewCell {
        let cell = subtitle == nil
            ? makeValueCell(title: title)
            : makeSubtitleCell(title: title, subtitle: subtitle!)
        cell.selectionStyle = .none
        let toggle = UISwitch()
        toggle.isOn = isOn
        toggle.onTintColor = MarcoColors.accentTint
        toggle.addAction(UIAction { [weak toggle] _ in
            guard let toggle = toggle else { return }
            MarcoHaptics.selection()
            onChange(toggle.isOn)
        }, for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }

    func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default))
        presentAlertSafely(alert)
    }

    /// Coordinated security-scoped reader for `UIDocumentPickerViewController` URLs (handles unmaterialized
    /// iCloud Drive / WeChat / Quark / Baidu FileProvider items cleanly with a hard byte cap).
    static func readSecurityScopedData(from url: URL, maxBytes: Int64 = 32 * 1024 * 1024) throws -> Data {
        let secured = url.startAccessingSecurityScopedResource()
        defer {
            if secured {
                url.stopAccessingSecurityScopedResource()
            }
        }
        if let vals = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let size = vals.fileSize,
           Int64(size) > maxBytes
        {
            throw MarcoError.invalidFormat("所选文件超过 \(maxBytes / (1024 * 1024)) MB 上限")
        }
        var coordError: NSError?
        var readResult: Result<Data, Error>?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { coordinatedUrl in
            do {
                let d = try Data(contentsOf: coordinatedUrl)
                if Int64(d.count) > maxBytes {
                    readResult = .failure(MarcoError.invalidFormat("所选文件超过 \(maxBytes / (1024 * 1024)) MB 上限"))
                } else {
                    readResult = .success(d)
                }
            } catch {
                readResult = .failure(error)
            }
        }
        if let res = readResult {
            return try res.get()
        }
        if let direct = try? Data(contentsOf: url) {
            guard Int64(direct.count) <= maxBytes else {
                throw MarcoError.invalidFormat("所选文件超过 \(maxBytes / (1024 * 1024)) MB 上限")
            }
            return direct
        }
        throw coordError ?? MarcoError.invalidFormat("无法读取所选本地文件")
    }

    /// Anchors an `.actionSheet` alert cleanly to the tapped cell on iPadOS instead of screen center.
    func anchorActionSheet(_ sheet: UIAlertController, to sourceView: UIView?) {
        anchorPopover(sheet.popoverPresentationController, to: sourceView)
    }

    /// Anchors any popover presentation controller (`UIActivityViewController`, `UIAlertController`, etc.)
    /// cleanly to the tapped view on iPadOS so presentations never crash or detach on iPad.
    func anchorPopover(_ popover: UIPopoverPresentationController?, to sourceView: UIView?) {
        guard let popover = popover else { return }
        let anchor = sourceView ?? view
        popover.sourceView = anchor
        popover.sourceRect = anchor?.bounds ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = [.up, .down]
    }

    /// One-tap export of a lossless cross-platform `.json` backup file via native iOS Share Sheet
    /// (supports Save to Files, iCloud Drive, AirDrop, WeChat, Notes, etc. on iPhone, Duo, and iPad).
    func exportBackupFileNow(sourceView: UIView?) {
        do {
            let json = try store.storage.exportBackupJson()
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = fmt.string(from: Date())
            let fileName = "MarcoMovie-Backup-\(stamp).json"
            let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("MarcoBackups", isDirectory: true)
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            let fileUrl = exportDir.appendingPathComponent(fileName)
            try Data(json.utf8).write(to: fileUrl, options: .atomic)

            let activityVC = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
            anchorPopover(activityVC.popoverPresentationController, to: sourceView)
            present(activityVC, animated: true)
        } catch {
            showMessage(title: "导出备份失败", message: error.localizedDescription)
        }
    }

    func presentAlertSafely(_ alert: UIAlertController, retriesRemaining: Int = 30) {
        if let existing = presentedViewController {
            let clsName = String(describing: type(of: existing))
            let isTransientPicker = existing is UIDocumentPickerViewController
                || clsName.contains("DocumentPicker")
                || clsName.contains("PHPicker")
            if isTransientPicker || existing.isBeingDismissed || existing.isBeingPresented {
                if let coordinator = existing.transitionCoordinator {
                    coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                        DispatchQueue.main.async {
                            self?.presentAlertSafely(alert, retriesRemaining: max(0, retriesRemaining - 1))
                        }
                    }
                    return
                }
                if retriesRemaining > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                        self?.presentAlertSafely(alert, retriesRemaining: retriesRemaining - 1)
                    }
                    return
                }
            }
        }
        guard alert.presentingViewController == nil else { return }
        if presentedViewController == nil {
            present(alert, animated: true)
        } else if let top = presentedViewController,
                  !(top is UIDocumentPickerViewController),
                  !top.isBeingDismissed
        {
            top.present(alert, animated: true)
        }
    }

    func makeSliderCell(
        title: String,
        value: Float,
        min: Float,
        max: Float,
        format: @escaping (Float) -> String,
        onChange: @escaping (Float) -> Void
    ) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = MarcoColors.cardSurface
        cell.selectionStyle = .none

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = title
        label.font = MarcoTypography.cardTitle
        label.textColor = MarcoColors.primaryText

        let valLabel = UILabel()
        valLabel.translatesAutoresizingMaskIntoConstraints = false
        valLabel.text = format(value)
        valLabel.font = MarcoTypography.monospacedDigits(size: 13, weight: .medium)
        valLabel.textColor = MarcoColors.secondaryText

        let slider = UISlider()
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.minimumValue = min
        slider.maximumValue = max
        slider.value = value
        slider.minimumTrackTintColor = MarcoColors.accentTint
        slider.addAction(UIAction { [weak slider, weak valLabel] _ in
            guard let slider = slider else { return }
            valLabel?.text = format(slider.value)
            onChange(slider.value)
        }, for: .valueChanged)

        cell.contentView.addSubview(label)
        cell.contentView.addSubview(valLabel)
        cell.contentView.addSubview(slider)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            label.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            valLabel.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            valLabel.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            slider.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
            slider.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            slider.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            slider.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
        ])
        return cell
    }

    func applyAiLockedRowAppearance(to cell: UITableViewCell, isToggleRow: Bool = false) {
        cell.textLabel?.textColor = MarcoColors.tertiaryText
        cell.detailTextLabel?.textColor = MarcoColors.tertiaryText
        if !isToggleRow {
            cell.accessoryType = .none
            let lockIcon = UIImageView(
                image: MarcoSymbols.image(
                    "lock.fill",
                    pointSize: 13,
                    weight: .semibold,
                    hierarchicalColor: MarcoColors.tertiaryText
                )
            )
            lockIcon.sizeToFit()
            cell.accessoryView = lockIcon
        }
    }

    func aiCredentialSummary(for instance: AiProviderInstance) -> String {
        if instance.authMode == .localNoAuth || AiService.isLoopbackBaseUrl(instance.baseUrl) {
            return "本地免密钥"
        }
        if instance.authMode.isOAuthMode {
            if let bundle = store.storage.aiOAuthTokenBundle(forInstanceId: instance.id), bundle.hasAccessToken {
                let label = !instance.accountLabel.isEmpty ? instance.accountLabel : bundle.accountLabel
                return label.isEmpty ? "OAuth 已授权" : "已授权（\(label)）"
            }
            let fallbackSecret = store.storage.aiSecret(forProfileId: instance.id).trimmingCharacters(in: .whitespacesAndNewlines)
            if !fallbackSecret.isEmpty {
                return "OAuth 密钥已就绪"
            }
            return "未授权"
        }
        let secret = store.storage.aiSecret(forProfileId: instance.id).trimmingCharacters(in: .whitespacesAndNewlines)
        return secret.isEmpty ? "未填 API Key" : "API Key 已就绪"
    }

    func promptAiLabPasscodeUnlock(
        onBeforeClear: (() -> Void)? = nil,
        onStateChanged: (() -> Void)? = nil
    ) {
        let alert = UIAlertController(
            title: "Ed25519 AI 实验室口令",
            message: "粘贴官方签发的 MMAILAB1.<payload>.<signature> 口令进行离线验签。",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "MMAILAB1..."
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if store.isAiLabUnlocked {
            alert.addAction(UIAlertAction(title: "清除口令并锁定", style: .destructive) { [weak self] _ in
                onBeforeClear?()
                self?.store.clearAiLabPasscode()
                self?.tableView.reloadData()
                onStateChanged?()
            })
        }
        alert.addAction(UIAlertAction(title: "验签解锁", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let token = alert?.textFields?.first?.text ?? ""
            switch self.store.unlockAiLab(passcode: token) {
            case .success(let claims):
                MarcoHaptics.success()
                self.tableView.reloadData()
                onStateChanged?()
                self.showMessage(title: "解锁成功", message: "已通过 Ed25519 离线验签，欢迎使用 AI 观影实验室（\(claims.subject)）。")
            case .failure(let err):
                MarcoHaptics.error()
                self.showMessage(title: "验签失败", message: err.localizedDescription)
            }
        })
        presentAlertSafely(alert)
    }
}

// MARK: - 1. 片源与订阅管理

public final class SourcesSettingsViewController: MarcoBaseSettingsTableController {
    private var subscriptions: [SubscriptionEntry] = []
    private var gatewayHealthNote: String = "点击检测与自建蜘蛛网关的连通性及延迟"
    private var isCheckingGateway = false

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "订阅与片源管理", store: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handlePrivacyOrStateChanged), name: .marcoPrivacyDidChange, object: nil)
        nc.addObserver(self, selector: #selector(handlePrivacyOrStateChanged), name: .marcoStateDidChange, object: nil)
        reloadList()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadList()
    }

    @objc private func handlePrivacyOrStateChanged() {
        reloadList()
    }

    private func reloadList() {
        subscriptions = store.storage.subscriptions().filter {
            $0.isEffectivelyPrivate == store.isPrivacySpaceUnlocked
        }
        tableView.reloadData()
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "资源库与片源管理"
        case 1: return "导入订阅源"
        case 2: return "已配置订阅（\(subscriptions.count)）"
        case 3: return "蜘蛛网关（BYO Spider Gateway）"
        case 4: return "本机内置脚本与解码运行时状态"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0: return "网盘账号授权请在「网盘账号」或首页右上角云盘入口管理。"
        case 3: return "启用后可将 Android JAR 类型的片源转发至您自建的蜘蛛网关节点。"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return 2
        case 2: return max(subscriptions.count, 1)
        case 3: return 3
        case 4: return 4
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                return makeSubtitleCell(
                    title: "添加资源库向导",
                    subtitle: "一键添加 Emby / Jellyfin / Plex / WebDAV / SMB / AList / 本地文件",
                    accessory: .disclosureIndicator
                )
            }
            let cell = makeSubtitleCell(
                title: "片源与线路批量管理",
                subtitle: "多选批量开启/停用、置顶、删除与恢复已删线路",
                accessory: .disclosureIndicator
            )
            cell.imageView?.image = MarcoSymbols.image(
                "slider.horizontal.3",
                pointSize: 18,
                weight: .medium,
                hierarchicalColor: MarcoColors.accentTint
            )
            cell.imageView?.tintColor = MarcoColors.accentTint
            cell.accessibilityIdentifier = "marco.settings.sources.batch_site_manager"
            return cell

        case 1:
            if indexPath.row == 0 {
                return makeSubtitleCell(
                    title: "添加远程 URL 订阅",
                    subtitle: "支持 TVBox / CatVod JSON、多仓地址与 Base64/隐写配置",
                    accessory: .disclosureIndicator
                )
            }
            return makeSubtitleCell(
                title: "粘贴本地 JSON 配置",
                subtitle: "直接导入文本格式的片源配置",
                accessory: .disclosureIndicator
            )

        case 2:
            if subscriptions.isEmpty {
                let cell = makeValueCell(title: "暂未导入任何订阅源")
                cell.selectionStyle = .none
                cell.textLabel?.textColor = MarcoColors.secondaryText
                return cell
            }
            let sub = subscriptions[indexPath.row]
            let depotNote: String = {
                if !sub.depots.isEmpty {
                    let activePart = sub.activeDepotName.isEmpty ? "" : " · 当前：\(sub.activeDepotName)"
                    return " · 多仓(\(sub.depots.count))\(activePart)"
                }
                return sub.activeDepotName.isEmpty ? "" : " · 仓：\(sub.activeDepotName)"
            }()
            let privNote = sub.isEffectivelyPrivate ? " · 隐私" : ""
            return makeSubtitleCell(
                title: sub.name,
                subtitle: "\(sub.siteCount) 站点 / \(sub.liveCount) 直播\(depotNote)\(privNote)",
                accessory: .disclosureIndicator
            )

        case 3:
            let gw = store.storage.spiderGatewayConfig()
            if indexPath.row == 0 {
                return makeToggleCell(title: "启用蜘蛛网关", isOn: gw.enabled) { [weak self] on in
                    guard let self = self else { return }
                    var next = self.store.storage.spiderGatewayConfig()
                    next.enabled = on
                    try? self.store.storage.saveSpiderGatewayConfig(next)
                    self.tableView.reloadSections(IndexSet(integer: 3), with: .none)
                }
            }
            if indexPath.row == 1 {
                return makeValueCell(
                    title: "网关地址与密钥",
                    detail: gw.baseUrl.isEmpty ? "未配置" : gw.baseUrl,
                    accessory: .disclosureIndicator
                )
            }
            return makeSubtitleCell(
                title: isCheckingGateway ? "正在检测网关连通性…" : "连通性检测",
                subtitle: gatewayHealthNote,
                accessory: .disclosureIndicator
            )

        default:
            let runtimes: [(String, Bool, String)] = [
                ("QuickJS 引擎（DRPY2 / JS 源）", MarcoBuildCapabilities.hasQuickJS, "已内置"),
                ("CatPaw Node.js 运行时", MarcoBuildCapabilities.hasCatpaw, MarcoBuildCapabilities.hasCatpaw ? "完整版已嵌入" : "轻量模拟器模式"),
                ("CPython 3 原生运行时", MarcoBuildCapabilities.hasCPython, MarcoBuildCapabilities.hasCPython ? "完整版已嵌入" : "轻量模拟器模式"),
                ("libmpv 全能播放内核", MarcoBuildCapabilities.hasMpv, MarcoBuildCapabilities.hasMpv ? "完整版已嵌入" : "轻量模拟器模式"),
            ]
            let info = runtimes[indexPath.row]
            let cell = makeValueCell(title: info.0, detail: info.2)
            cell.detailTextLabel?.textColor = info.1 ? MarcoColors.success : MarcoColors.secondaryText
            cell.selectionStyle = .none
            return cell
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)
        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                AddResourceLibraryViewController.presentSheet(from: self, store: store)
            } else {
                let picker = SitePickerViewController(store: store)
                if let nav = navigationController {
                    nav.pushViewController(picker, animated: true)
                } else {
                    SitePickerViewController.presentSheet(from: self, store: store)
                }
            }
        case 1:
            indexPath.row == 0 ? promptAddUrlSubscription() : promptAddJsonSubscription()
        case 2:
            guard indexPath.row < subscriptions.count else { return }
            presentSubscriptionActions(subscriptions[indexPath.row], sourceView: tappedCell)
        case 3 where indexPath.row == 1:
            promptConfigureGateway()
        case 3 where indexPath.row == 2:
            checkSpiderGatewayHealth()
        default:
            break
        }
    }

    public override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 2 && !subscriptions.isEmpty
    }

    public override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, indexPath.section == 2, indexPath.row < subscriptions.count else { return }
        let target = subscriptions[indexPath.row]
        store.storage.removeSubscription(id: target.id)
        store.reloadConfig()
        if !target.isEffectivelyPrivate {
            store.scheduleAutoSyncIfEnabled(delaySeconds: 2.5)
        }
        reloadList()
    }

    private func promptAddUrlSubscription() {
        let baseMessage = "输入您的自有合规订阅 URL（支持单仓、多仓 /dc 与 Base64/隐写配置）。"
        let message = store.isPrivacySpaceUnlocked
            ? "当前处于隐私空间 · 新增片源仅保存在隐私空间内，退出后自动隐藏且绝不云同步。\n\n\(baseMessage)"
            : baseMessage
        let alert = UIAlertController(
            title: "添加远程订阅源",
            message: message,
            preferredStyle: .alert
        )
        alert.addTextField { $0.placeholder = "名称（选填）" }
        alert.addTextField {
            $0.placeholder = "https://source.example/config.json"
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "导入", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let name = alert?.textFields?.first?.text ?? ""
            let url = alert?.textFields?.last?.text ?? ""
            guard !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let saved = try await self.store.addSubscriptionFromUrl(
                        url,
                        name: name,
                        isPrivate: self.store.isPrivacySpaceUnlocked
                    )
                    self.reloadList()
                    if !saved.depots.isEmpty {
                        let active = saved.activeDepotName.isEmpty ? "默认仓" : saved.activeDepotName
                        self.showMessage(
                            title: "多仓导入成功",
                            message: "已解析 \(saved.depots.count) 个子仓库，当前默认：\(active)（\(saved.siteCount) 站点 / \(saved.liveCount) 直播）。"
                        )
                    }
                } catch {
                    self.showMessage(title: "导入失败", message: error.localizedDescription)
                }
            }
        })
        present(alert, animated: true)
    }

    private func promptAddJsonSubscription() {
        let baseMessage = "粘贴完整单仓或多仓 JSON 文本内容。"
        let message = store.isPrivacySpaceUnlocked
            ? "当前处于隐私空间 · 新增片源仅保存在隐私空间内，退出后自动隐藏且绝不云同步。\n\n\(baseMessage)"
            : baseMessage
        let alert = UIAlertController(title: "导入本地 JSON 配置", message: message, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "订阅名称" }
        alert.addTextField { $0.placeholder = "粘贴 JSON 文本" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let name = alert?.textFields?.first?.text ?? "本地订阅"
            let raw = alert?.textFields?.last?.text ?? ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let saved = try await self.store.addSubscriptionFromRawInput(
                        raw,
                        name: name,
                        isPrivate: self.store.isPrivacySpaceUnlocked
                    )
                    self.reloadList()
                    if !saved.depots.isEmpty {
                        let active = saved.activeDepotName.isEmpty ? "默认仓" : saved.activeDepotName
                        self.showMessage(title: "多仓导入成功", message: "已解析 \(saved.depots.count) 个子仓库，当前默认：\(active)。")
                    }
                } catch {
                    self.showMessage(title: "解析失败", message: error.localizedDescription)
                }
            }
        })
        present(alert, animated: true)
    }

    private func presentSubscriptionActions(_ sub: SubscriptionEntry, sourceView: UIView?) {
        let detailMsg: String = {
            if !sub.warehouseUrl.isEmpty {
                let active = sub.activeDepotName.isEmpty ? "默认仓" : sub.activeDepotName
                return "多仓（\(sub.depots.count) 仓）· 当前：\(active)\n\(sub.warehouseUrl)"
            }
            return sub.url.isEmpty ? "本地 JSON 配置" : sub.url
        }()
        let sheet = UIAlertController(title: sub.name, message: detailMsg, preferredStyle: .actionSheet)
        anchorActionSheet(sheet, to: sourceView)

        if !sub.depots.isEmpty {
            sheet.addAction(UIAlertAction(title: "切换 / 合并子仓库（共 \(sub.depots.count) 个）…", style: .default) { [weak self] _ in
                guard let self = self else { return }
                let picker = MultiDepotPickerViewController(subscription: sub) { [weak self] _ in
                    self?.reloadList()
                }
                if let nav = self.navigationController {
                    nav.pushViewController(picker, animated: true)
                } else {
                    MultiDepotPickerViewController.presentSheet(from: self, subscription: sub) { [weak self] _ in
                        self?.reloadList()
                    }
                }
            })
        }

        if !sub.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !sub.warehouseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            sheet.addAction(UIAlertAction(title: "刷新更新", style: .default) { [weak self] _ in
                Task { [weak self] in
                    guard let self = self else { return }
                    do {
                        let updated = try await self.store.refreshSubscription(sub)
                        self.reloadList()
                        let depotInfo = updated.depots.isEmpty ? "" : " · 共 \(updated.depots.count) 仓"
                        self.showMessage(
                            title: "订阅已刷新",
                            message: "「\(updated.name)」已更新（\(updated.siteCount) 站点 / \(updated.liveCount) 直播\(depotInfo)）。"
                        )
                    } catch {
                        self.showMessage(title: "刷新失败", message: error.localizedDescription)
                    }
                }
            })
        }

        sheet.addAction(UIAlertAction(title: sub.enabled ? "禁用此订阅" : "启用此订阅", style: .default) { [weak self] _ in
            guard let self = self else { return }
            var all = self.store.storage.subscriptions()
            if let idx = all.firstIndex(where: { $0.id == sub.id }) {
                all[idx].enabled.toggle()
                self.store.storage.saveSubscriptions(all)
                self.store.reloadConfig()
                if !sub.isEffectivelyPrivate {
                    self.store.scheduleAutoSyncIfEnabled(delaySeconds: 2.5)
                }
                self.reloadList()
            }
        })
        sheet.addAction(UIAlertAction(title: "删除订阅", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.store.storage.removeSubscription(id: sub.id)
            self.store.reloadConfig()
            if !sub.isEffectivelyPrivate {
                self.store.scheduleAutoSyncIfEnabled(delaySeconds: 2.5)
            }
            self.reloadList()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptConfigureGateway() {
        let gw = store.storage.spiderGatewayConfig()
        let alert = UIAlertController(title: "配置蜘蛛网关", message: "输入您自建的网关地址与鉴权 Token。", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "https://gateway.example"
            $0.text = gw.baseUrl
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
        }
        alert.addTextField {
            $0.placeholder = "网关密钥 Token（存入钥匙串）"
            $0.text = gw.token
            $0.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            var next = gw
            next.baseUrl = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            next.token = alert?.textFields?.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? self.store.storage.saveSpiderGatewayConfig(next)
            self.tableView.reloadSections(IndexSet(integer: 3), with: .none)
        })
        present(alert, animated: true)
    }

    private func checkSpiderGatewayHealth() {
        guard !isCheckingGateway else { return }
        let gw = store.storage.spiderGatewayConfig()
        isCheckingGateway = true
        gatewayHealthNote = "正在连接 \(gw.normalizedBaseUrl.isEmpty ? "蜘蛛网关" : gw.normalizedBaseUrl)…"
        tableView.reloadSections(IndexSet(integer: 3), with: .none)

        Task { [weak self] in
            guard let self = self else { return }
            let client = SpiderGatewayClient()
            let health = await client.checkHealth(config: gw)
            self.isCheckingGateway = false
            self.gatewayHealthNote = health.message
            self.tableView.reloadSections(IndexSet(integer: 3), with: .none)
            self.showMessage(
                title: health.ok ? "蜘蛛网关连接正常" : "蜘蛛网关不可用",
                message: health.message
            )
        }
    }
}

// MARK: - 2. 网盘账号（11 大网盘）

public final class NetdiskAccountsSettingsViewController: MarcoBaseSettingsTableController {
    private var orderedDrives: [NetdiskProvider] = NetdiskProvider.defaultOrder

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "网盘授权与配置中心", store: store)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        loadDriveOrder()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadDriveOrder()
    }

    private func loadDriveOrder() {
        let raw = store.storage.preferences().netdiskDriveOrder
        let mapped = raw.compactMap { NetdiskProvider.fromKey($0) }
        var result = mapped
        for p in NetdiskProvider.defaultOrder where !result.contains(p) {
            result.append(p)
        }
        orderedDrives = result
        tableView.reloadData()
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "统一配置中心与线路优先级"
        case 1: return "11 大网盘授权状态"
        case 2: return "选线策略"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1: return "网盘凭据采用 Apple Keychain 加密存储，一次授权即可全片源复用。"
        case 2: return "开启后，多网盘分享线路并存时将自动优先排列已登录网盘。"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return orderedDrives.count
        case 2: return 1
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                return makeSubtitleCell(
                    title: "打开统一配置中心",
                    subtitle: "已授权 \(store.loggedInNetdiskCount)/\(NetdiskProvider.defaultOrder.count) · 支持网页登录、内嵌扫码与一键校验",
                    accessory: .disclosureIndicator
                )
            }
            let orderChain = orderedDrives.map(\.tvName).joined(separator: " > ")
            return makeSubtitleCell(
                title: "调整网盘线路优先级",
                subtitle: "当前顺序：\(orderChain)",
                accessory: .disclosureIndicator
            )
        }
        if indexPath.section == 1 {
            let provider = orderedDrives[indexPath.row]
            let loggedIn = store.storage.isNetdiskLoggedIn(provider.rawValue)
            let cell = makeValueCell(
                title: provider.displayName,
                detail: loggedIn ? "已登录" : "未登录",
                accessory: .disclosureIndicator
            )
            cell.detailTextLabel?.textColor = loggedIn ? MarcoColors.success : MarcoColors.secondaryText
            return cell
        }
        let prefs = store.storage.preferences()
        return makeToggleCell(
            title: "优先选择已登录网盘线路",
            isOn: prefs.prioritizeLoggedInDrives
        ) { [weak self] on in
            guard let self = self else { return }
            self.store.storage.updatePreferences { $0.prioritizeLoggedInDrives = on }
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                openConfigCenter(initialDriveFilter: nil)
            } else {
                IOSDrivePrioritySheetViewController.presentSheet(from: self, store: store) { [weak self] in
                    self?.loadDriveOrder()
                }
            }
        } else if indexPath.section == 1 {
            let provider = orderedDrives[indexPath.row]
            openConfigCenter(initialDriveFilter: provider)
        }
    }

    private func openConfigCenter(initialDriveFilter: NetdiskProvider?) {
        if let nav = navigationController {
            guard nav.topViewController === self, nav.transitionCoordinator == nil else {
                return
            }
            let center = ConfigCenterViewController(store: store, initialDriveFilter: initialDriveFilter)
            nav.pushViewController(center, animated: true)
        } else {
            ConfigCenterViewController.presentSheet(
                from: self,
                store: store,
                initialDriveFilter: initialDriveFilter
            )
        }
    }
}

// MARK: - 3. 媒体库与局域网（Emby / Jellyfin / Plex / WebDAV / AList / SMB2）

public final class MediaLibrarySettingsViewController: MarcoBaseSettingsTableController {
    private var embyAccounts: [EmbyAccount] = []
    private var otherAccounts: [MediaLibraryAccount] = []

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "媒体库与局域网", store: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handlePrivacyOrStateChanged), name: .marcoPrivacyDidChange, object: nil)
        nc.addObserver(self, selector: #selector(handlePrivacyOrStateChanged), name: .marcoStateDidChange, object: nil)
        reloadAccounts()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadAccounts()
    }

    @objc private func handlePrivacyOrStateChanged() {
        reloadAccounts()
    }

    private func reloadAccounts() {
        let isPriv = store.isPrivacySpaceUnlocked
        embyAccounts = store.storage.embyAccounts(isPrivate: isPriv)
        otherAccounts = store.storage.mediaLibraryAccounts(isPrivate: isPriv)
        tableView.reloadData()
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "添加媒体服务器或局域网共享"
        case 1: return "Emby 服务器（\(embyAccounts.count)）"
        case 2: return "Jellyfin / Plex / WebDAV / AList / SMB2（\(otherAccounts.count)）"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return max(embyAccounts.count, 1)
        case 2: return max(otherAccounts.count, 1)
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            return makeSubtitleCell(
                title: "打开资源库添加向导",
                subtitle: "支持 Emby、Jellyfin、Plex、WebDAV、SMB、AList、本地文件夹",
                accessory: .disclosureIndicator
            )
        }
        if indexPath.section == 1 {
            if embyAccounts.isEmpty {
                let c = makeValueCell(title: "未添加 Emby 账号")
                c.selectionStyle = .none
                c.textLabel?.textColor = MarcoColors.secondaryText
                return c
            }
            let acc = embyAccounts[indexPath.row]
            return makeSubtitleCell(title: acc.label.isEmpty ? "Emby" : acc.label, subtitle: "\(acc.baseUrl) · 点击进入浏览（左滑编辑/测速/移除）", accessory: .disclosureIndicator)
        }
        if otherAccounts.isEmpty {
            let c = makeValueCell(title: "未添加其他媒体库或 SMB 共享")
            c.selectionStyle = .none
            c.textLabel?.textColor = MarcoColors.secondaryText
            return c
        }
        let acc = otherAccounts[indexPath.row]
        let addr = acc.baseUrl.isEmpty ? (acc.host.isEmpty ? acc.path : "\(acc.host)/\(acc.shareName)") : acc.baseUrl
        return makeSubtitleCell(title: "[\(acc.kind.displayName)] \(acc.label)", subtitle: "\(addr) · 点击进入浏览（左滑编辑/测速/移除）", accessory: .disclosureIndicator)
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            AddResourceLibraryViewController.presentSheet(from: self, store: store) { [weak self] in
                self?.reloadAccounts()
            }
        } else if indexPath.section == 1, indexPath.row < embyAccounts.count {
            let acc = embyAccounts[indexPath.row]
            let browser = store.makeBrowserViewController(for: .emby(acc))
            navigationController?.pushViewController(browser, animated: true)
        } else if indexPath.section == 2, indexPath.row < otherAccounts.count {
            let acc = otherAccounts[indexPath.row]
            let browser = store.makeBrowserViewController(for: .mediaAccount(acc))
            navigationController?.pushViewController(browser, animated: true)
        }
    }

    public override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        (indexPath.section == 1 && !embyAccounts.isEmpty) || (indexPath.section == 2 && !otherAccounts.isEmpty)
    }

    public override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        if indexPath.section == 1, indexPath.row < embyAccounts.count {
            let acc = embyAccounts[indexPath.row]
            return makeSwipeActions(
                onDelete: { [weak self] in self?.removeEmbyAccount(acc) },
                onTest: { [weak self] in
                    guard let self = self else { return }
                    self.testConnection(site: self.store.makeMediaLibrarySite(forEmby: acc))
                },
                onEdit: { [weak self] in
                    guard let self = self else { return }
                    AddResourceLibraryViewController.presentEditSheet(from: self, store: self.store, emby: acc) { [weak self] in
                        self?.reloadAccounts()
                    }
                }
            )
        }
        if indexPath.section == 2, indexPath.row < otherAccounts.count {
            let acc = otherAccounts[indexPath.row]
            return makeSwipeActions(
                onDelete: { [weak self] in self?.removeMediaAccount(acc) },
                onTest: { [weak self] in
                    guard let self = self else { return }
                    self.testConnection(site: self.store.makeMediaLibrarySite(forMediaAccount: acc))
                },
                onEdit: (acc.kind == .local || acc.kind == .personalCloud) ? nil : { [weak self] in
                    guard let self = self else { return }
                    AddResourceLibraryViewController.presentEditSheet(from: self, store: self.store, mediaAccount: acc) { [weak self] in
                        self?.reloadAccounts()
                    }
                }
            )
        }
        return nil
    }

    public override func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        if indexPath.section == 1, indexPath.row < embyAccounts.count {
            let acc = embyAccounts[indexPath.row]
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                guard let self = self else { return nil }
                return UIMenu(title: acc.label, children: [
                    UIAction(title: "进入浏览", image: UIImage(systemName: "play.rectangle.on.rectangle")) { [weak self] _ in
                        guard let self = self else { return }
                        self.navigationController?.pushViewController(self.store.makeBrowserViewController(for: .emby(acc)), animated: true)
                    },
                    UIAction(title: "编辑参数", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                        guard let self = self else { return }
                        AddResourceLibraryViewController.presentEditSheet(from: self, store: self.store, emby: acc) { [weak self] in
                            self?.reloadAccounts()
                        }
                    },
                    UIAction(title: "测试连通性", image: UIImage(systemName: "bolt.horizontal")) { [weak self] _ in
                        guard let self = self else { return }
                        self.testConnection(site: self.store.makeMediaLibrarySite(forEmby: acc))
                    },
                    UIAction(title: "移除", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                        self?.removeEmbyAccount(acc)
                    },
                ])
            }
        }
        if indexPath.section == 2, indexPath.row < otherAccounts.count {
            let acc = otherAccounts[indexPath.row]
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                guard let self = self else { return nil }
                var actions: [UIAction] = [
                    UIAction(title: "进入浏览", image: UIImage(systemName: "folder.fill")) { [weak self] _ in
                        guard let self = self else { return }
                        self.navigationController?.pushViewController(self.store.makeBrowserViewController(for: .mediaAccount(acc)), animated: true)
                    },
                ]
                if acc.kind != .local && acc.kind != .personalCloud {
                    actions.append(UIAction(title: "编辑参数", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                        guard let self = self else { return }
                        AddResourceLibraryViewController.presentEditSheet(from: self, store: self.store, mediaAccount: acc) { [weak self] in
                            self?.reloadAccounts()
                        }
                    })
                }
                actions.append(UIAction(title: "测试连通性", image: UIImage(systemName: "bolt.horizontal")) { [weak self] _ in
                    guard let self = self else { return }
                    self.testConnection(site: self.store.makeMediaLibrarySite(forMediaAccount: acc))
                })
                actions.append(UIAction(title: "移除", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                    self?.removeMediaAccount(acc)
                })
                return UIMenu(title: acc.label, children: actions)
            }
        }
        return nil
    }

    private func makeSwipeActions(
        onDelete: @escaping () -> Void,
        onTest: @escaping () -> Void,
        onEdit: (() -> Void)?
    ) -> UISwipeActionsConfiguration {
        var actions: [UIContextualAction] = []
        let del = UIContextualAction(style: .destructive, title: "移除") { _, _, done in
            onDelete()
            done(true)
        }
        actions.append(del)
        let test = UIContextualAction(style: .normal, title: "测速") { _, _, done in
            onTest()
            done(true)
        }
        test.backgroundColor = MarcoColors.accentTint
        actions.append(test)
        if let onEdit = onEdit {
            let edit = UIContextualAction(style: .normal, title: "编辑") { _, _, done in
                onEdit()
                done(true)
            }
            edit.backgroundColor = .systemOrange
            actions.append(edit)
        }
        let cfg = UISwipeActionsConfiguration(actions: actions)
        cfg.performsFirstActionWithFullSwipe = false
        return cfg
    }

    private func removeEmbyAccount(_ acc: EmbyAccount) {
        store.storage.deleteEmbyAccount(key: acc.key)
        store.reloadConfig()
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        reloadAccounts()
    }

    private func removeMediaAccount(_ acc: MediaLibraryAccount) {
        store.storage.deleteMediaLibraryAccount(kind: acc.kind, key: acc.key)
        store.reloadConfig()
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        reloadAccounts()
    }

    private func testConnection(site: CmsSite) {
        Task { [weak self] in
            guard let self = self else { return }
            let started = Date()
            do {
                let home = try await self.store.cmsClient.fetchHome(site: site, storage: self.store.storage)
                let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
                self.showMessage(
                    title: "连接成功（\(ms) ms）",
                    message: "检测到 \(home.categories.count) 个分区，\(home.listing.videos.count) 项媒体条目。"
                )
            } catch {
                self.showMessage(title: "连接失败", message: error.localizedDescription)
            }
        }
    }
}

// MARK: - 4. 播放与解码内核

public final class PlaybackSettingsViewController: MarcoBaseSettingsTableController {
    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "播放与解码内核", store: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleExternalStateChanged),
            name: .marcoStateDidChange,
            object: nil
        )
    }

    @objc private func handleExternalStateChanged() {
        guard isViewLoaded else { return }
        tableView.reloadData()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    private func updatePlaybackPreference(_ mutation: (inout PlaybackPreferences) -> Void) {
        store.storage.updatePreferences(mutation)
        NotificationCenter.default.post(name: .marcoStateDidChange, object: nil)
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "工具栏与线路策略"
        case 1: return "全屏播放双击手势自定义"
        case 2: return "双解码内核与画质音效"
        case 3: return "播放行为、HUD 与片头片尾"
        case 4: return "网络缓冲、缓存上限与去广告"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return "全屏播放时双击屏幕左 / 中 / 右区域可触发对应快捷操作，修改后立即同步至播放器。"
        }
        return nil
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return 3
        case 2: return 6
        case 3: return 10
        case 4: return 3
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let prefs = store.storage.preferences()

        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                let count = PlayerToolbarItemDescriptor.normalize(prefs.iosPlayerToolbarItems).count
                return makeValueCell(title: "自定义播放器工具栏", detail: "已启用 \(count) 项", accessory: .disclosureIndicator)
            }
            return makeValueCell(title: "网盘线路与来源优先级", detail: "排序与偏好", accessory: .disclosureIndicator)

        case 1:
            switch indexPath.row {
            case 0:
                let cell = makeValueCell(
                    title: "左区双击（< 33%）",
                    detail: prefs.doubleTapLeftAction.title,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.double_tap.left"
                return cell
            case 1:
                let cell = makeValueCell(
                    title: "中区双击（33%–67%）",
                    detail: prefs.doubleTapCenterAction.title,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.double_tap.center"
                return cell
            default:
                let cell = makeValueCell(
                    title: "右区双击（> 67%）",
                    detail: prefs.doubleTapRightAction.title,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.double_tap.right"
                return cell
            }

        case 2:
            switch indexPath.row {
            case 0:
                let mpvHint = MarcoBuildCapabilities.hasMpv ? "" : "（仅 AVPlayer 可用）"
                return makeValueCell(title: "默认播放内核", detail: "\(prefs.iosEngineMode.shortLabel)\(mpvHint)", accessory: .disclosureIndicator)
            case 1:
                return makeValueCell(title: "HDR 色调映射", detail: prefs.hdrToneMapping.labelZh, accessory: .disclosureIndicator)
            case 2:
                return makeToggleCell(
                    title: "HDR10 原生 EDR 输出（实验）",
                    subtitle: "默认关闭（BT.2390 色彩直通）；开启后在 XDR/OLED 屏尝试实验性原生 EDR",
                    isOn: prefs.experimentalHdr10NativeEdr
                ) { [weak self] on in
                    self?.updatePlaybackPreference { $0.experimentalHdr10NativeEdr = on }
                }
            case 3:
                return makeToggleCell(title: "Anime4K 轻量化超分", subtitle: "在 libmpv 模式下启用低功耗动漫锐化着色器", isOn: prefs.anime4kLightweight) { [weak self] on in
                    self?.updatePlaybackPreference { $0.anime4kLightweight = on }
                }
            case 4:
                return makeToggleCell(
                    title: "libmpv 高内存大缓冲 (256 MiB)",
                    subtitle: "在 6 GB 及以上内存设备的 libmpv 模式下增大预读缓存，减少 4K 卡顿",
                    isOn: prefs.iosMpvLargeBuffer
                ) { [weak self] on in
                    self?.updatePlaybackPreference { $0.iosMpvLargeBuffer = on }
                }
            default:
                return makeValueCell(title: "人声增强预设", detail: prefs.vocalLoudness.labelZh, accessory: .disclosureIndicator)
            }

        case 3:
            switch indexPath.row {
            case 0:
                return makeToggleCell(title: "自动连播下一集", isOn: prefs.autoNext) { [weak self] on in
                    self?.updatePlaybackPreference { $0.autoNext = on }
                }
            case 1:
                return makeSliderCell(
                    title: "默认播放倍速",
                    value: Float(PlayerSpeedGestureMath.clampAndQuantizeSpeed(prefs.playSpeed)),
                    min: Float(PlayerSpeedGestureMath.minSpeed),
                    max: Float(PlayerSpeedGestureMath.maxSpeed),
                    format: { PlayerSpeedGestureMath.formatSpeed(Double($0)) }
                ) { [weak self] raw in
                    let quantized = PlayerSpeedGestureMath.clampAndQuantizeSpeed(Double(raw))
                    self?.updatePlaybackPreference { $0.playSpeed = quantized }
                }
            case 2:
                return makeValueCell(title: "默认画面缩放", detail: MarcoVideoAspectMode.fromPreference(prefs.defaultAspectMode).displayTitle, accessory: .disclosureIndicator)
            case 3:
                return makeStepperCell(title: "默认跳过片头", valueSec: prefs.skipIntroSec) { [weak self] sec in
                    self?.updatePlaybackPreference { $0.skipIntroSec = sec }
                }
            case 4:
                return makeStepperCell(title: "默认跳过片尾", valueSec: prefs.skipOutroSec) { [weak self] sec in
                    self?.updatePlaybackPreference { $0.skipOutroSec = sec }
                }
            case 5:
                return makeToggleCell(
                    title: "常驻播放时间与当前时钟",
                    subtitle: "无 HUD 播放时在右上角简洁显示播放进度、总时长与当前时间",
                    isOn: prefs.playerAlwaysShowClock
                ) { [weak self] on in
                    self?.updatePlaybackPreference { $0.playerAlwaysShowClock = on }
                }
            case 6:
                let cell = makeValueCell(
                    title: "播放页剧名艺术字显示",
                    detail: prefs.playerClearLogoVisibilityMode.labelZh,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.playback.clear_logo_visibility"
                return cell
            case 7:
                let cell = makeValueCell(
                    title: "播放页剧名艺术字位置",
                    detail: prefs.playerClearLogoPosition.labelZh,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.playback.clear_logo_position"
                return cell
            case 8:
                let pct = Int((PlaybackPreferences.clampPlayerClearLogoScale(prefs.playerClearLogoScale) * 100.0).rounded())
                let ox = Int(PlaybackPreferences.clampPlayerClearLogoOffset(prefs.playerClearLogoOffsetX).rounded())
                let oy = Int(PlaybackPreferences.clampPlayerClearLogoOffset(prefs.playerClearLogoOffsetY).rounded())
                let summary = (ox == 0 && oy == 0) ? "\(pct)%" : "\(pct)% · (\(ox), \(oy))"
                let cell = makeValueCell(
                    title: "剧名艺术字大小与位置微调",
                    detail: summary,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.playback.clear_logo_tuning"
                return cell
            default:
                let fontSize = Int(PlaybackPreferences.clampSubtitleFontSize(prefs.subtitleFontSize).rounded())
                let offsetY = Int(PlaybackPreferences.clampSubtitleBottomOffset(prefs.subtitleBottomOffsetPt).rounded())
                let posSummary = offsetY == 0 ? "默认位置" : (offsetY > 0 ? "上移 \(offsetY) pt" : "下移 \(-offsetY) pt")
                let cell = makeValueCell(
                    title: "字幕大小与位置（纯文字无背景框）",
                    detail: "\(fontSize) pt · \(posSummary)",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.playback.subtitle_appearance"
                return cell
            }

        default:
            switch indexPath.row {
            case 0:
                return makeToggleCell(
                    title: "网盘 4K 并发分片缓冲代理",
                    subtitle: "启用本地 Range Proxy 以提升高码率网盘拖动与起播速度",
                    isOn: prefs.playerKernel == "range_proxy"
                ) { [weak self] on in
                    self?.updatePlaybackPreference { $0.playerKernel = on ? "range_proxy" : "avkit" }
                }
            case 1:
                return makeToggleCell(
                    title: "HLS 切片去广告过滤",
                    subtitle: "自动剥离 M3U8 中混入的第三方插播广告切片",
                    isOn: prefs.hlsAdStripEnabled
                ) { [weak self] on in
                    self?.updatePlaybackPreference { $0.hlsAdStripEnabled = on }
                }
            default:
                let capText = prefs.diskCacheMaxMb == 0 ? "关闭磁盘预缓" : "\(prefs.diskCacheMaxMb) MB"
                return makeValueCell(title: "磁盘流媒体缓存上限", detail: capText, accessory: .disclosureIndicator)
            }
        }
    }

    private func makeStepperCell(title: String, valueSec: Int, onChange: @escaping (Int) -> Void) -> UITableViewCell {
        let cell = makeValueCell(title: title, detail: "\(valueSec) 秒")
        cell.selectionStyle = .none
        let stepper = UIStepper()
        stepper.minimumValue = 0
        stepper.maximumValue = 300
        stepper.stepValue = 5
        stepper.value = Double(valueSec)
        stepper.addAction(UIAction { [weak stepper, weak cell] _ in
            guard let stepper = stepper else { return }
            MarcoHaptics.light()
            let sec = Int(stepper.value)
            cell?.detailTextLabel?.text = "\(sec) 秒"
            onChange(sec)
        }, for: .valueChanged)
        cell.accessoryView = stepper
        return cell
    }

    private func presentDoubleTapActionPicker(forZone zone: Int, indexPath: IndexPath, sourceView: UIView?) {
        let prefs = store.storage.preferences()
        let currentAction: DoubleTapZoneAction
        let title: String
        switch zone {
        case 0:
            currentAction = prefs.doubleTapLeftAction
            title = "左区双击（< 33%）"
        case 1:
            currentAction = prefs.doubleTapCenterAction
            title = "中区双击（33%–67%）"
        default:
            currentAction = prefs.doubleTapRightAction
            title = "右区双击（> 67%）"
        }

        let sheet = UIAlertController(
            title: title,
            message: "选择全屏播放时双击该区域执行的快捷操作",
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)

        for action in DoubleTapZoneAction.allCases {
            let label = (action == currentAction) ? "✓ \(action.title)" : action.title
            sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                guard let self = self else { return }
                MarcoHaptics.selection()
                self.updatePlaybackPreference { next in
                    switch zone {
                    case 0: next.doubleTapLeftAction = action
                    case 1: next.doubleTapCenterAction = action
                    default: next.doubleTapRightAction = action
                    }
                }
                self.tableView.reloadRows(at: [indexPath], with: .none)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)

        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            let vc = PlayerToolbarCustomizerViewController(store: store) { [weak self] _ in
                NotificationCenter.default.post(name: .marcoStateDidChange, object: nil)
                self?.tableView.reloadData()
            }
            navigationController?.pushViewController(vc, animated: true)

        case (0, 1):
            IOSDrivePrioritySheetViewController.presentSheet(from: self, store: store)

        case (1, 0), (1, 1), (1, 2):
            presentDoubleTapActionPicker(forZone: indexPath.row, indexPath: indexPath, sourceView: tappedCell)

        case (2, 0):
            let sheet = UIAlertController(title: "选择默认播放内核", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for mode in IosPlaybackEngineMode.allCases {
                sheet.addAction(UIAlertAction(title: mode.labelZh, style: .default) { [weak self] _ in
                    self?.updatePlaybackPreference { $0.iosEngineMode = mode }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (2, 1):
            let sheet = UIAlertController(title: "HDR 色调映射算法", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for mode in IosHdrToneMappingMode.allCases {
                sheet.addAction(UIAlertAction(title: mode.labelZh, style: .default) { [weak self] _ in
                    self?.updatePlaybackPreference { $0.hdrToneMapping = mode }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (2, 5):
            let sheet = UIAlertController(title: "人声增强预设", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for preset in VocalLoudnessPreset.allCases {
                sheet.addAction(UIAlertAction(title: preset.labelZh, style: .default) { [weak self] _ in
                    self?.updatePlaybackPreference { $0.vocalLoudness = preset }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (3, 1):
            break

        case (3, 2):
            let sheet = UIAlertController(title: "默认画面缩放", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for mode in MarcoVideoAspectMode.allCases {
                sheet.addAction(UIAlertAction(title: mode.displayTitle, style: .default) { [weak self] _ in
                    self?.updatePlaybackPreference { $0.defaultAspectMode = mode.rawValue }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (3, 6):
            let currentMode = store.storage.preferences().playerClearLogoVisibilityMode
            let sheet = UIAlertController(
                title: "播放页剧名艺术字显示",
                message: "选择全屏播放时透明剧名艺术字 ClearLogo 的显示策略；拉起 HUD 控制栏时艺术字会自动隐藏，避免遮挡操作区",
                preferredStyle: .actionSheet
            )
            anchorActionSheet(sheet, to: tappedCell)
            for mode in PlayerClearLogoVisibilityMode.allCases {
                let label = (mode == currentMode) ? "✓ \(mode.labelZh)" : mode.labelZh
                sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                    MarcoHaptics.selection()
                    self?.updatePlaybackPreference { $0.playerClearLogoVisibilityMode = mode }
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (3, 7):
            let currentPos = store.storage.preferences().playerClearLogoPosition
            let sheet = UIAlertController(
                title: "播放页剧名艺术字位置",
                message: "选择全屏播放时透明剧名艺术字停靠角落，位置固定不随 HUD 跳动并自动避让字幕与摄像头挖孔",
                preferredStyle: .actionSheet
            )
            anchorActionSheet(sheet, to: tappedCell)
            for pos in PlayerClearLogoPosition.allCases {
                let label = (pos == currentPos) ? "✓ \(pos.labelZh)" : pos.labelZh
                sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                    MarcoHaptics.selection()
                    self?.updatePlaybackPreference { $0.playerClearLogoPosition = pos }
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (3, 8):
            let vc = PlayerClearLogoTuningViewController(store: store) { [weak self] in
                self?.tableView.reloadRows(at: [indexPath], with: .none)
            }
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .pageSheet
            if #available(iOS 15.0, *), let sheet = nav.sheetPresentationController {
                sheet.detents = [.medium(), .large()]
                sheet.prefersGrabberVisible = true
            }
            present(nav, animated: true)

        case (3, 9):
            let vc = SubtitleAppearanceSettingsViewController(store: store) { [weak self] in
                self?.tableView.reloadRows(at: [indexPath], with: .none)
            }
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .pageSheet
            if #available(iOS 15.0, *), let sheet = nav.sheetPresentationController {
                sheet.detents = [.medium(), .large()]
                sheet.prefersGrabberVisible = true
            }
            present(nav, animated: true)

        case (4, 2):
            let options: [(Int, String)] = [(0, "关闭磁盘预缓"), (256, "256 MB"), (512, "512 MB（推荐）"), (1024, "1024 MB"), (2048, "2048 MB")]
            let sheet = UIAlertController(title: "磁盘流媒体缓存上限", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for (mb, label) in options {
                sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                    self?.updatePlaybackPreference { $0.diskCacheMaxMb = mb }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        default:
            break
        }
    }
}

/// Req #2: Interactive ClearLogo size slider + manual X/Y offset tuning sheet in Playback Settings.
private final class PlayerClearLogoTuningViewController: UIViewController {
    private let store: AppStateStore
    private let onChanged: () -> Void

    private let previewStageView = UIView()
    private let previewLogoChip = UILabel()
    private let scaleSlider = UISlider()
    private let scaleValueLabel = UILabel()
    private let offsetXSlider = UISlider()
    private let offsetXValueLabel = UILabel()
    private let offsetYSlider = UISlider()
    private let offsetYValueLabel = UILabel()

    init(store: AppStateStore, onChanged: @escaping () -> Void) {
        self.store = store
        self.onChanged = onChanged
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "剧名艺术字大小与位置"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "恢复默认",
            style: .plain,
            target: self,
            action: #selector(handleReset)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: self,
            action: #selector(handleDone)
        )

        previewStageView.translatesAutoresizingMaskIntoConstraints = false
        previewStageView.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        previewStageView.layer.cornerRadius = 16
        previewStageView.layer.cornerCurve = .continuous
        previewStageView.layer.borderWidth = 0.8
        previewStageView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        previewStageView.clipsToBounds = true

        previewLogoChip.text = "MARCO MOVIE"
        previewLogoChip.font = UIFont.systemFont(ofSize: 15, weight: .heavy)
        previewLogoChip.textColor = .white
        previewLogoChip.textAlignment = .center
        previewLogoChip.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        previewLogoChip.layer.cornerRadius = 8
        previewLogoChip.clipsToBounds = true
        previewLogoChip.adjustsFontSizeToFitWidth = true
        previewLogoChip.minimumScaleFactor = 0.55
        previewStageView.addSubview(previewLogoChip)

        let scaleRow = makeSliderCard(
            title: "显示大小",
            slider: scaleSlider,
            valueLabel: scaleValueLabel,
            minVal: Float(PlaybackPreferences.playerClearLogoMinScale),
            maxVal: Float(PlaybackPreferences.playerClearLogoMaxScale),
            accessibilityId: "marco.settings.clear_logo.scale_slider",
            action: #selector(handleSliderChanged)
        )
        let offsetXRow = makeSliderCard(
            title: "左右微调 X",
            slider: offsetXSlider,
            valueLabel: offsetXValueLabel,
            minVal: Float(-PlaybackPreferences.playerClearLogoMaxOffsetPt),
            maxVal: Float(PlaybackPreferences.playerClearLogoMaxOffsetPt),
            accessibilityId: "marco.settings.clear_logo.offset_x_slider",
            action: #selector(handleSliderChanged)
        )
        let offsetYRow = makeSliderCard(
            title: "上下微调 Y",
            slider: offsetYSlider,
            valueLabel: offsetYValueLabel,
            minVal: Float(-PlaybackPreferences.playerClearLogoMaxOffsetPt),
            maxVal: Float(PlaybackPreferences.playerClearLogoMaxOffsetPt),
            accessibilityId: "marco.settings.clear_logo.offset_y_slider",
            action: #selector(handleSliderChanged)
        )

        let hintLabel = UILabel()
        hintLabel.text = "艺术字固定停靠在画面安全区内，不会随播放器 HUD 显隐上下跳动。所有调整立即同步至播放器。"
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.textColor = .secondaryLabel
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [previewStageView, scaleRow, offsetXRow, offsetYRow, hintLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            previewStageView.heightAnchor.constraint(equalTo: previewStageView.widthAnchor, multiplier: 9.0 / 16.0),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -18),
        ])

        syncFromPreferences()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updatePreviewFrame()
    }

    private func makeSliderCard(
        title: String,
        slider: UISlider,
        valueLabel: UILabel,
        minVal: Float,
        maxVal: Float,
        accessibilityId: String,
        action: Selector
    ) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label

        valueLabel.font = MarcoTypography.monospacedDigits(size: 13.5, weight: .semibold)
        valueLabel.textColor = .secondaryLabel
        valueLabel.textAlignment = .right

        let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        topRow.axis = .horizontal
        topRow.alignment = .center

        slider.minimumValue = minVal
        slider.maximumValue = maxVal
        slider.accessibilityIdentifier = accessibilityId
        slider.addTarget(self, action: action, for: .valueChanged)

        let vStack = UIStackView(arrangedSubviews: [topRow, slider])
        vStack.translatesAutoresizingMaskIntoConstraints = false
        vStack.axis = .vertical
        vStack.spacing = 8
        card.addSubview(vStack)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            vStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            vStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            vStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
        ])
        return card
    }

    private func syncFromPreferences() {
        let prefs = store.storage.preferences()
        scaleSlider.value = Float(PlaybackPreferences.clampPlayerClearLogoScale(prefs.playerClearLogoScale))
        offsetXSlider.value = Float(PlaybackPreferences.clampPlayerClearLogoOffset(prefs.playerClearLogoOffsetX))
        offsetYSlider.value = Float(PlaybackPreferences.clampPlayerClearLogoOffset(prefs.playerClearLogoOffsetY))
        updateValueLabels()
        updatePreviewFrame()
    }

    private func updateValueLabels() {
        let pct = Int((Double(scaleSlider.value) * 100.0).rounded())
        let ox = Int(Double(offsetXSlider.value).rounded())
        let oy = Int(Double(offsetYSlider.value).rounded())
        scaleValueLabel.text = "\(pct)%"
        offsetXValueLabel.text = ox > 0 ? "+\(ox) pt" : "\(ox) pt"
        offsetYValueLabel.text = oy > 0 ? "+\(oy) pt" : "\(oy) pt"
    }

    private func updatePreviewFrame() {
        let stageW = Double(previewStageView.bounds.width)
        let stageH = Double(previewStageView.bounds.height)
        guard stageW > 40, stageH > 40 else { return }
        // Compute against a 844x390 reference cinema canvas and scale proportionally into previewStageView
        let refW = 844.0
        let refH = 390.0
        let prefs = store.storage.preferences()
        let refRect = DuoPostureLayoutMath.playerClearLogoOverlayRect(
            position: prefs.playerClearLogoPosition,
            stageRect: DuoLayoutRect(x: 0, y: 0, width: refW, height: refH),
            logoAspectRatio: 2.8,
            isPad: false,
            scale: Double(scaleSlider.value),
            manualOffsetX: Double(offsetXSlider.value),
            manualOffsetY: Double(offsetYSlider.value)
        )
        let sx = stageW / refW
        let sy = stageH / refH
        previewLogoChip.frame = CGRect(
            x: refRect.x * sx,
            y: refRect.y * sy,
            width: max(36.0, refRect.width * sx),
            height: max(14.0, refRect.height * sy)
        )
    }

    @objc private func handleSliderChanged() {
        let nextScale = PlaybackPreferences.clampPlayerClearLogoScale(Double(scaleSlider.value))
        let nextX = PlaybackPreferences.clampPlayerClearLogoOffset(Double(offsetXSlider.value))
        let nextY = PlaybackPreferences.clampPlayerClearLogoOffset(Double(offsetYSlider.value))
        updateValueLabels()
        store.storage.updatePreferences { prefs in
            prefs.playerClearLogoScale = nextScale
            prefs.playerClearLogoOffsetX = nextX
            prefs.playerClearLogoOffsetY = nextY
        }
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        updatePreviewFrame()
        onChanged()
    }

    @objc private func handleReset() {
        MarcoHaptics.selection()
        scaleSlider.value = 1.0
        offsetXSlider.value = 0.0
        offsetYSlider.value = 0.0
        handleSliderChanged()
    }

    @objc private func handleDone() {
        dismiss(animated: true)
    }
}

/// Interactive borderless pure-text subtitle size & vertical position sheet in Playback Settings.
private final class SubtitleAppearanceSettingsViewController: UIViewController {
    private let store: AppStateStore
    private let onChanged: () -> Void

    private let previewStageView = UIView()
    private let previewSubtitleLabel = UILabel()
    private var previewSubtitleBottomConstraint: NSLayoutConstraint?
    private let fontSizeSlider = UISlider()
    private let fontSizeValueLabel = UILabel()
    private let positionSlider = UISlider()
    private let positionValueLabel = UILabel()

    init(store: AppStateStore, onChanged: @escaping () -> Void) {
        self.store = store
        self.onChanged = onChanged
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "字幕大小与位置"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "恢复默认",
            style: .plain,
            target: self,
            action: #selector(handleReset)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: self,
            action: #selector(handleDone)
        )

        previewStageView.translatesAutoresizingMaskIntoConstraints = false
        previewStageView.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        previewStageView.layer.cornerRadius = 16
        previewStageView.layer.cornerCurve = .continuous
        previewStageView.layer.borderWidth = 0.8
        previewStageView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        previewStageView.clipsToBounds = true

        previewSubtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        previewSubtitleLabel.backgroundColor = .clear
        previewSubtitleLabel.numberOfLines = 3
        previewSubtitleLabel.textAlignment = .center
        previewSubtitleLabel.accessibilityIdentifier = "marco.settings.subtitle.preview_label"
        previewStageView.addSubview(previewSubtitleLabel)

        let bottomConstraint = previewSubtitleLabel.bottomAnchor.constraint(
            equalTo: previewStageView.bottomAnchor,
            constant: -16
        )
        previewSubtitleBottomConstraint = bottomConstraint
        NSLayoutConstraint.activate([
            previewSubtitleLabel.centerXAnchor.constraint(equalTo: previewStageView.centerXAnchor),
            previewSubtitleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previewStageView.leadingAnchor, constant: 12),
            previewSubtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: previewStageView.trailingAnchor, constant: -12),
            bottomConstraint,
        ])

        let sizeRow = makeSliderCard(
            title: "字体大小",
            slider: fontSizeSlider,
            valueLabel: fontSizeValueLabel,
            minVal: Float(PlaybackPreferences.subtitleMinFontSize),
            maxVal: Float(PlaybackPreferences.subtitleMaxFontSize),
            accessibilityId: "marco.settings.subtitle.font_size_slider",
            action: #selector(handleSliderChanged)
        )
        let positionRow = makeSliderCard(
            title: "垂直位置",
            slider: positionSlider,
            valueLabel: positionValueLabel,
            minVal: Float(PlaybackPreferences.subtitleMinBottomOffsetPt),
            maxVal: Float(PlaybackPreferences.subtitleMaxBottomOffsetPt),
            accessibilityId: "marco.settings.subtitle.position_slider",
            action: #selector(handleSliderChanged)
        )

        let hintLabel = UILabel()
        hintLabel.text = "字幕采用纯文字黑边投影渲染，不显示背景框；字体大小与垂直位置调整实时同步至播放器，也可在播放页「字幕/弹幕」菜单内随时微调。"
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.textColor = .secondaryLabel
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [previewStageView, sizeRow, positionRow, hintLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            previewStageView.heightAnchor.constraint(equalTo: previewStageView.widthAnchor, multiplier: 9.0 / 16.0),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -18),
        ])

        syncFromPreferences()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updatePreviewAppearance()
    }

    private func makeSliderCard(
        title: String,
        slider: UISlider,
        valueLabel: UILabel,
        minVal: Float,
        maxVal: Float,
        accessibilityId: String,
        action: Selector
    ) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label

        valueLabel.font = MarcoTypography.monospacedDigits(size: 13.5, weight: .semibold)
        valueLabel.textColor = .secondaryLabel
        valueLabel.textAlignment = .right

        let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        topRow.axis = .horizontal
        topRow.alignment = .center

        slider.minimumValue = minVal
        slider.maximumValue = maxVal
        slider.accessibilityIdentifier = accessibilityId
        slider.addTarget(self, action: action, for: .valueChanged)

        let vStack = UIStackView(arrangedSubviews: [topRow, slider])
        vStack.translatesAutoresizingMaskIntoConstraints = false
        vStack.axis = .vertical
        vStack.spacing = 8
        card.addSubview(vStack)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            vStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            vStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            vStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
        ])
        return card
    }

    private func syncFromPreferences() {
        let prefs = store.storage.preferences()
        fontSizeSlider.value = Float(PlaybackPreferences.clampSubtitleFontSize(prefs.subtitleFontSize))
        positionSlider.value = Float(PlaybackPreferences.clampSubtitleBottomOffset(prefs.subtitleBottomOffsetPt))
        updateValueLabels()
        updatePreviewAppearance()
    }

    private func updateValueLabels() {
        let sizePt = Int(Double(fontSizeSlider.value).rounded())
        let offsetY = Int(Double(positionSlider.value).rounded())
        fontSizeValueLabel.text = "\(sizePt) pt"
        if offsetY == 0 {
            positionValueLabel.text = "默认位置"
        } else if offsetY > 0 {
            positionValueLabel.text = "上移 +\(offsetY) pt"
        } else {
            positionValueLabel.text = "下移 \(offsetY) pt"
        }
    }

    private func updatePreviewAppearance() {
        let stageH = max(120.0, Double(previewStageView.bounds.height))
        let scale = min(1.0, max(0.50, stageH / 360.0))
        let rawFontPt = PlaybackPreferences.clampSubtitleFontSize(Double(fontSizeSlider.value))
        let previewFontPt = max(10.0, rawFontPt * scale)
        let offsetY = PlaybackPreferences.clampSubtitleBottomOffset(Double(positionSlider.value))

        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.90)
        shadow.shadowBlurRadius = 3.5
        shadow.shadowOffset = CGSize(width: 0, height: 1.5)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = max(2.0, CGFloat(previewFontPt) * 0.14)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: CGFloat(previewFontPt), weight: .semibold),
            .foregroundColor: UIColor.white,
            .strokeColor: UIColor.black.withAlphaComponent(0.92),
            .strokeWidth: -3.2,
            .shadow: shadow,
            .paragraphStyle: paragraph,
        ]
        previewSubtitleLabel.attributedText = NSAttributedString(
            string: "纯净无框字幕预览\nPure Text Borderless Subtitle",
            attributes: attributes
        )

        let baseBottom = 18.0 * scale
        let rawBottom = baseBottom + offsetY * scale
        let clampedBottom = min(max(rawBottom, 4.0), max(24.0, stageH - 46.0))
        previewSubtitleBottomConstraint?.constant = -CGFloat(clampedBottom)
    }

    @objc private func handleSliderChanged() {
        let nextSize = PlaybackPreferences.clampSubtitleFontSize(Double(fontSizeSlider.value).rounded())
        let nextOffset = PlaybackPreferences.clampSubtitleBottomOffset(Double(positionSlider.value).rounded())
        updateValueLabels()
        store.storage.updatePreferences { prefs in
            prefs.subtitleFontSize = nextSize
            prefs.subtitleBottomOffsetPt = nextOffset
        }
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        updatePreviewAppearance()
        onChanged()
    }

    @objc private func handleReset() {
        MarcoHaptics.selection()
        fontSizeSlider.value = Float(PlaybackPreferences.subtitleDefaultFontSize)
        positionSlider.value = 0.0
        handleSliderChanged()
    }

    @objc private func handleDone() {
        dismiss(animated: true)
    }
}

// MARK: - 5. 弹幕设置（三轨道 + 速度字号透明度 + 独立屏蔽词管理器 + 弹弹服务器）

private final class DanmuBlockRulesViewController: MarcoBaseSettingsTableController {
    private var rules: [String] = []

    init(store: AppStateStore) {
        super.init(pageTitle: "弹幕屏蔽词管理", store: store)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: MarcoSymbols.image("plus", pointSize: 16, weight: .semibold),
            style: .plain,
            target: self,
            action: #selector(addRuleTapped)
        )
        reloadRules()
    }

    private func reloadRules() {
        rules = store.storage.danmuSettings().blockRules
        tableView.reloadData()
    }

    private func saveRules() {
        var next = store.storage.danmuSettings()
        next.blockRules = rules
        store.storage.saveDanmuSettings(next)
        tableView.reloadData()
    }

    @objc private func addRuleTapped() {
        let alert = UIAlertController(
            title: "添加屏蔽规则",
            message: "支持纯关键词（如：剧透）或 /正则/ 表达式（如：/广告\\d+/）。",
            preferredStyle: .alert
        )
        alert.addTextField { $0.placeholder = "关键词或 /正则/" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "添加", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let rule = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rule.isEmpty, !self.rules.contains(rule) else { return }
            self.rules.append(rule)
            self.saveRules()
        })
        present(alert, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { rules.isEmpty ? 1 : 2 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "已生效规则（\(rules.count) 条）" : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "左滑任意规则可删除，支持关键词或 /正则/ 表达式。" : nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return max(rules.count, 1) }
        return 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if rules.isEmpty {
                let c = makeValueCell(title: "暂无屏蔽规则，轻点右上角「+」添加")
                c.selectionStyle = .none
                c.textLabel?.textColor = MarcoColors.secondaryText
                return c
            }
            let rule = rules[indexPath.row]
            let isRegex = rule.hasPrefix("/") && rule.hasSuffix("/") && rule.count > 2
            let c = makeValueCell(title: rule, detail: isRegex ? "正则" : "关键词")
            c.selectionStyle = .none
            return c
        }
        let clearCell = UITableViewCell(style: .default, reuseIdentifier: nil)
        clearCell.backgroundColor = MarcoColors.cardSurface
        clearCell.textLabel?.text = "清空全部屏蔽规则"
        clearCell.textLabel?.font = MarcoTypography.bodySemibold
        clearCell.textLabel?.textColor = MarcoColors.destructive
        clearCell.textLabel?.textAlignment = .center
        return clearCell
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0 && !rules.isEmpty
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, indexPath.section == 0, indexPath.row < rules.count else { return }
        rules.remove(at: indexPath.row)
        saveRules()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 {
            rules.removeAll()
            saveRules()
        }
    }
}

public final class DanmuSettingsViewController: MarcoBaseSettingsTableController {
    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "弹幕与字幕", store: store)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    private func updateDanmuSettings(_ mutation: (inout DanmuSettings) -> Void) {
        var next = store.storage.danmuSettings()
        mutation(&next)
        store.storage.saveDanmuSettings(next)
        NotificationCenter.default.post(name: .marcoStateDidChange, object: nil)
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 6 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "弹弹服务器"
        case 1: return "三轨道过滤开关"
        case 2: return "屏蔽词与正则规则（\(store.storage.danmuSettings().blockRules.count) 条）"
        case 3: return "弹幕显示与排版参数"
        case 4: return "在线字幕搜索与 API 配置"
        case 5: return "AI 字幕精译与残缺覆盖"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "不内置任何默认地址，请自行添加兼容 DandanPlay 协议的自有服务器。"
        }
        if section == 4 {
            return "配置射手网 (ASSRT) Token、OpenSubtitles API Key 或自定义字幕搜索接口后，可在播放器「字幕/弹幕 → 在线搜索字幕…」中直接检索并挂载外挂字幕。"
        }
        if section == 5 {
            return "播放已有匹配字幕时可一键替换为 AI 精译版本；检测到未译、乱码或截断类残缺字幕时支持直接覆盖修正。"
        }
        return nil
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 3
        case 1: return 3
        case 2: return 1
        case 3: return 6
        case 4: return 1
        case 5: return 4
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let ds = store.storage.danmuSettings()
        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                return makeToggleCell(title: "启用弹幕渲染", isOn: ds.enabled) { [weak self] on in
                    self?.updateDanmuSettings { $0.enabled = on }
                }
            }
            if indexPath.row == 1 {
                let count = DanmuService.parseConfiguredOrigins(ds.serverUrls).count
                return makeValueCell(title: "自定义弹弹服务器", detail: count == 0 ? "未配置" : "\(count) 个来源", accessory: .disclosureIndicator)
            }
            return makeValueCell(title: "AppId / AppSecret（选填）", detail: ds.appId.isEmpty ? "未填写" : ds.appId, accessory: .disclosureIndicator)

        case 1:
            switch indexPath.row {
            case 0:
                return makeToggleCell(title: "滚动弹幕轨道", isOn: ds.showScroll) { [weak self] on in
                    self?.updateDanmuSettings { $0.showScroll = on }
                }
            case 1:
                return makeToggleCell(title: "顶部固定弹幕轨道", isOn: ds.showTop) { [weak self] on in
                    self?.updateDanmuSettings { $0.showTop = on }
                }
            default:
                return makeToggleCell(title: "底部固定弹幕轨道", isOn: ds.showBottom) { [weak self] on in
                    self?.updateDanmuSettings { $0.showBottom = on }
                }
            }

        case 2:
            let preview = ds.blockRules.isEmpty ? "暂无屏蔽规则 · 轻点添加关键词或 /正则/" : ds.blockRules.prefix(4).joined(separator: "、")
            return makeSubtitleCell(title: "管理屏蔽关键词与正则（\(ds.blockRules.count) 条）", subtitle: preview, accessory: .disclosureIndicator)

        case 3:
            switch indexPath.row {
            case 0:
                return makeSliderCell(title: "不透明度", value: Float(ds.opacity), min: 0.2, max: 1.0, format: { "\(Int($0 * 100))%" }) { [weak self] v in
                    self?.updateDanmuSettings { $0.opacity = Double(v) }
                }
            case 1:
                return makeSliderCell(title: "字体大小", value: Float(ds.fontSize), min: 14, max: 32, format: { "\(Int($0)) pt" }) { [weak self] v in
                    self?.updateDanmuSettings { $0.fontSize = Double(Int(v)) }
                }
            case 2:
                return makeSliderCell(title: "滚动速度", value: Float(ds.speedMultiplier), min: 0.75, max: 1.5, format: { String(format: "%.2fx", $0) }) { [weak self] v in
                    self?.updateDanmuSettings { $0.speedMultiplier = Double(v) }
                }
            case 3:
                return makeSliderCell(title: "显示区域", value: Float(ds.displayArea), min: 0.25, max: 1.0, format: { "\(Int($0 * 100))%" }) { [weak self] v in
                    self?.updateDanmuSettings { $0.displayArea = Double(v) }
                }
            case 4:
                return makeSliderCell(title: "最大同屏行数", value: Float(ds.maxRows), min: 2, max: 14, format: { "\(Int($0)) 行" }) { [weak self] v in
                    self?.updateDanmuSettings { $0.maxRows = Int(v) }
                }
            default:
                let secOffset = Double(ds.timeOffsetMs) / 1000.0
                let cell = makeValueCell(title: "默认弹幕时间轴偏移", detail: String(format: "%+.1f 秒", secOffset))
                cell.selectionStyle = .none
                let stepper = UIStepper()
                stepper.minimumValue = -30.0
                stepper.maximumValue = 30.0
                stepper.stepValue = 0.5
                stepper.value = secOffset
                stepper.addAction(UIAction { [weak self, weak stepper, weak cell] _ in
                    guard let self = self, let stepper = stepper else { return }
                    MarcoHaptics.light()
                    let val = stepper.value
                    cell?.detailTextLabel?.text = String(format: "%+.1f 秒", val)
                    self.updateDanmuSettings { $0.timeOffsetMs = Int((val * 1000).rounded()) }
                }, for: .valueChanged)
                cell.accessoryView = stepper
                return cell
            }

        case 4:
            let creds = OnlineSubtitleCredentials.load(
                from: store.storage,
                isPrivateSpace: store.isPrivacySpaceUnlocked
            )
            let summary: String = {
                if creds.configuredProviders.isEmpty {
                    return "未配置 · 点击配置射手网 / OpenSubtitles / 自定义 API"
                }
                let names = creds.configuredProviders.map(\.shortLabel).joined(separator: " · ")
                return "已配置：\(names)"
            }()
            let cell = makeSubtitleCell(
                title: "在线字幕站 API 配置",
                subtitle: summary,
                accessory: .disclosureIndicator
            )
            cell.accessibilityIdentifier = "marco.settings.danmu.online_subtitle_api"
            return cell

        default:
            let aiCfg = store.storage.aiConfig()
            switch indexPath.row {
            case 0:
                return makeToggleCell(
                    title: "启用 AI 字幕精译",
                    subtitle: "将原匹配字幕润色精译为地道中文字幕",
                    isOn: aiCfg.subtitleTranslateEnabled
                ) { [weak self] on in
                    self?.updateAiSubtitleConfig { $0.subtitleTranslateEnabled = on }
                }
            case 1:
                return makeValueCell(
                    title: "精译替换策略",
                    detail: aiCfg.subtitleRefinementMode.title,
                    accessory: .disclosureIndicator
                )
            case 2:
                return makeToggleCell(
                    title: "残缺字幕自动直接覆盖",
                    subtitle: "检测到未译/乱码/中途截断字幕时直接覆盖修正",
                    isOn: aiCfg.autoOverwriteIncompleteSubtitles
                ) { [weak self] on in
                    self?.updateAiSubtitleConfig { $0.autoOverwriteIncompleteSubtitles = on }
                }
            default:
                return makeValueCell(
                    title: "精译字幕显示样式",
                    detail: aiCfg.subtitleDisplayStyle.title,
                    accessory: .disclosureIndicator
                )
            }
        }
    }

    private func updateAiSubtitleConfig(_ mutation: (inout AiConfig) -> Void) {
        var next = store.storage.aiConfig()
        mutation(&next)
        store.storage.saveAiConfig(next)
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 && indexPath.row == 1 {
            let current = store.storage.danmuSettings().serverUrls
            let alert = UIAlertController(title: "配置自定义弹弹服务器", message: "输入兼容 DandanPlay 协议的自有服务器地址（多个可用逗号或换行分隔）。", preferredStyle: .alert)
            alert.addTextField {
                $0.placeholder = "https://danmu.example"
                $0.text = current
                $0.keyboardType = .URL
                $0.autocapitalizationType = .none
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
                guard let self = self else { return }
                let raw = (alert?.textFields?.first?.text ?? "").replacingOccurrences(of: ",", with: "\n")
                var next = self.store.storage.danmuSettings()
                next.serverUrls = raw
                self.store.storage.saveDanmuSettings(next)
                if !self.store.isPrivacySpaceUnlocked {
                    let origins = DanmuService.parseConfiguredOrigins(raw).map { DanmuSourceEntry(url: $0) }
                    let doc = DanmuSourceSyncDocument(
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
                        revision: self.store.storage.danmuSyncDocument().revision + 1,
                        initialized: true,
                        sources: origins
                    )
                    self.store.storage.saveDanmuSyncDocuments(current: doc)
                }
                self.tableView.reloadData()
            })
            present(alert, animated: true)
        } else if indexPath.section == 0 && indexPath.row == 2 {
            let ds = store.storage.danmuSettings()
            let alert = UIAlertController(title: "弹幕鉴权信息（选填）", message: "仅当您的私有弹幕服务器需要签名鉴权时填写。", preferredStyle: .alert)
            alert.addTextField { $0.placeholder = "AppId"; $0.text = ds.appId }
            alert.addTextField { $0.placeholder = "AppSecret（存入钥匙串）"; $0.text = ds.appSecret; $0.isSecureTextEntry = true }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
                guard let self = self else { return }
                var next = self.store.storage.danmuSettings()
                next.appId = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                next.appSecret = alert?.textFields?.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self.store.storage.saveDanmuSettings(next)
                self.tableView.reloadData()
            })
            present(alert, animated: true)
        } else if indexPath.section == 2 {
            let rulesVC = DanmuBlockRulesViewController(store: store)
            navigationController?.pushViewController(rulesVC, animated: true)
        } else if indexPath.section == 4 {
            let apiConfigVC = OnlineSubtitleApiConfigViewController(
                store: store,
                isPrivateSpace: store.isPrivacySpaceUnlocked
            )
            apiConfigVC.onCredentialsChanged = { [weak self] in
                self?.tableView.reloadSections(IndexSet(integer: 4), with: .none)
            }
            navigationController?.pushViewController(apiConfigVC, animated: true)
        } else if indexPath.section == 5 && indexPath.row == 1 {
            let current = store.storage.aiConfig().subtitleRefinementMode
            let sheet = UIAlertController(title: "AI 字幕精译策略", message: "选择匹配字幕与残缺字幕的精译覆盖方式", preferredStyle: .actionSheet)
            for mode in AiSubtitleRefinementMode.allCases {
                let mark = mode == current ? " ✓" : ""
                sheet.addAction(UIAlertAction(title: "\(mode.title)\(mark)", style: .default) { [weak self] _ in
                    self?.updateAiSubtitleConfig { $0.subtitleRefinementMode = mode }
                    self?.tableView.reloadSections(IndexSet(integer: 5), with: .none)
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            anchorActionSheet(sheet, to: tableView.cellForRow(at: indexPath))
            present(sheet, animated: true)
        } else if indexPath.section == 5 && indexPath.row == 3 {
            let current = store.storage.aiConfig().subtitleDisplayStyle
            let sheet = UIAlertController(title: "精译字幕显示样式", message: nil, preferredStyle: .actionSheet)
            for style in AiSubtitleDisplayStyle.allCases {
                let mark = style == current ? " ✓" : ""
                sheet.addAction(UIAlertAction(title: "\(style.title)\(mark)", style: .default) { [weak self] _ in
                    self?.updateAiSubtitleConfig { $0.subtitleDisplayStyle = style }
                    self?.tableView.reloadSections(IndexSet(integer: 5), with: .none)
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            anchorActionSheet(sheet, to: tableView.cellForRow(at: indexPath))
            present(sheet, animated: true)
        }
    }
}

// MARK: - 6. 云同步与扫码快传（WebDAV Presets + Connectivity Test + LanConfigServer + QR Bind）

public final class CloudSyncAndLanSettingsViewController: MarcoBaseSettingsTableController {
    private static let webDavPresets: [(name: String, url: String, hint: String)] = [
        ("坚果云（Jianguoyun）", "https://dav.jianguoyun.com/dav/MarcoMovie/", "请填写注册邮箱与坚果云「应用专用密码」"),
        ("Nextcloud", "https://nextcloud.example/remote.php/dav/files/username/MarcoMovie/", "替换域名与 username 为您的 Nextcloud 路径"),
        ("群晖 Synology NAS", "https://nas.example:5006/MarcoMovie/", "群晖 WebDAV Server 默认 HTTPS 端口 5006"),
        ("AList / OpenList WebDAV", "http://alist.example:5244/dav/MarcoMovie/", "使用 AList 具备写入权限的账号密码"),
        ("自定义 WebDAV 地址", "", "填写任意兼容 WebDAV 的 HTTPS/HTTP 目录地址"),
    ]

    private var activeLanBindUrl: String?
    private var activeLanWebUrl: String?
    private var syncStatusNote: String = ""
    private var testStatusNote: String = "点击一键验证 WebDAV 连通性与账号权限"
    private var isTestingWebDav = false

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "云同步与局域网快传", store: store)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            store.lanServer.stop()
        }
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "WebDAV 跨端双向云同步"
        case 1: return "局域网扫码快传与接收码"
        case 2: return "本地备份与恢复"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 6
        case 1: return activeLanBindUrl == nil ? 2 : 3
        case 2: return 4
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cfg = store.storage.loadWebDavConfig()

        switch indexPath.section {
        case 0:
            switch indexPath.row {
            case 0:
                return makeSubtitleCell(
                    title: "常用 WebDAV 预设模板",
                    subtitle: "坚果云 / Nextcloud / 群晖 NAS / AList / 自定义",
                    accessory: .disclosureIndicator
                )
            case 1:
                return makeValueCell(title: "WebDAV 地址与账号", detail: cfg.isConfigured ? cfg.url : "未配置", accessory: .disclosureIndicator)
            case 2:
                return makeSubtitleCell(
                    title: isTestingWebDav ? "正在测试 WebDAV 连通性…" : "一键测试 WebDAV 连通性",
                    subtitle: testStatusNote,
                    accessory: .disclosureIndicator
                )
            case 3:
                return makeToggleCell(title: "自动同步", subtitle: "启动及收藏、观看记录、订阅变动时自动与 WebDAV 双向同步", isOn: cfg.autoSync) { [weak self] on in
                    guard let self = self else { return }
                    var next = self.store.storage.loadWebDavConfig()
                    next.autoSync = on
                    try? self.store.storage.saveWebDavConfig(next)
                    if on {
                        self.store.scheduleAutoSyncIfEnabled(delaySeconds: 0.5)
                    }
                }
            case 4:
                return makeToggleCell(title: "同步弹幕源清单（.danmu.json）", isOn: cfg.syncDanmu) { [weak self] on in
                    guard let self = self else { return }
                    var next = self.store.storage.loadWebDavConfig()
                    next.syncDanmu = on
                    try? self.store.storage.saveWebDavConfig(next)
                }
            default:
                let status = !syncStatusNote.isEmpty ? syncStatusNote : (cfg.lastSyncStatus.isEmpty ? "就绪" : cfg.lastSyncStatus)
                return makeSubtitleCell(title: "立即同步到 WebDAV", subtitle: status, accessory: .disclosureIndicator)
            }

        case 1:
            if indexPath.row == 0 {
                return makeSubtitleCell(
                    title: activeLanBindUrl == nil ? "启动局域网快传与接收码" : "刷新局域网接收码",
                    subtitle: activeLanWebUrl ?? "开启本机临时 HTTP 服务，支持电视/电脑扫码互传配置",
                    accessory: .disclosureIndicator
                )
            }
            if indexPath.row == 1 && activeLanBindUrl != nil, let qrPayload = activeLanBindUrl {
                let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
                cell.backgroundColor = MarcoColors.cardSurface
                cell.selectionStyle = .none

                let qrImg = MarcoQrCodeGenerator.image(for: qrPayload, size: CGSize(width: 180, height: 180))
                let iv = UIImageView(image: qrImg)
                iv.translatesAutoresizingMaskIntoConstraints = false
                iv.contentMode = .scaleAspectFit
                iv.applyContinuousCorners(12)

                let hint = UILabel()
                hint.translatesAutoresizingMaskIntoConstraints = false
                hint.text = "使用另一台 Marco Movie 扫描此加密绑定码\n浏览器访问：\(activeLanWebUrl ?? "")"
                hint.font = MarcoTypography.caption
                hint.textColor = MarcoColors.secondaryText
                hint.textAlignment = .center
                hint.numberOfLines = 0

                cell.contentView.addSubview(iv)
                cell.contentView.addSubview(hint)
                NSLayoutConstraint.activate([
                    iv.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 16),
                    iv.centerXAnchor.constraint(equalTo: cell.contentView.centerXAnchor),
                    iv.widthAnchor.constraint(equalToConstant: 176),
                    iv.heightAnchor.constraint(equalToConstant: 176),

                    hint.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 10),
                    hint.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                    hint.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                    hint.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -14),
                ])
                return cell
            }
            return makeSubtitleCell(
                title: "扫描电视 / 电脑端绑定二维码",
                subtitle: "调用原生相机扫码绑定 WebDAV 或接收配置",
                accessory: .disclosureIndicator
            )

        default:
            switch indexPath.row {
            case 0:
                let cell = makeSubtitleCell(
                    title: "一键导出备份文件（.json）",
                    subtitle: "导出订阅、收藏、历史与偏好为 JSON 文件，可一键存至「文件」/ iCloud / 隔空投送",
                    accessory: .disclosureIndicator
                )
                cell.textLabel?.textColor = MarcoColors.accentTint
                cell.imageView?.image = MarcoSymbols.image("square.and.arrow.up", pointSize: 16, weight: .semibold)?
                    .withRenderingMode(.alwaysTemplate)
                cell.imageView?.tintColor = MarcoColors.accentTint
                cell.accessibilityIdentifier = "marco.settings.backup.export_file"
                return cell
            case 1:
                let cell = makeSubtitleCell(
                    title: "从备份文件一键恢复（.json）",
                    subtitle: "从「文件」或 iCloud 选择 Marco Movie JSON 备份文件立即还原",
                    accessory: .disclosureIndicator
                )
                cell.imageView?.image = MarcoSymbols.image("square.and.arrow.down", pointSize: 16, weight: .semibold)?
                    .withRenderingMode(.alwaysTemplate)
                cell.imageView?.tintColor = MarcoColors.accentTint
                cell.accessibilityIdentifier = "marco.settings.backup.import_file"
                return cell
            case 2:
                return makeValueCell(title: "复制公开备份 JSON 到剪贴板", accessory: .disclosureIndicator)
            default:
                return makeValueCell(title: "从剪贴板恢复备份 JSON", accessory: .disclosureIndicator)
            }
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)
        switch indexPath.section {
        case 0 where indexPath.row == 0:
            presentWebDavPresetPicker(sourceView: tappedCell)
        case 0 where indexPath.row == 1:
            promptWebDavConfig(prefillUrl: nil, hint: nil)
        case 0 where indexPath.row == 2:
            testWebDavConnectivity()
        case 0 where indexPath.row == 5:
            runSyncNow()
        case 1 where indexPath.row == 0:
            startLanTransferServer()
        case 1:
            if (activeLanBindUrl == nil && indexPath.row == 1) || (activeLanBindUrl != nil && indexPath.row == 2) {
                openQrBinder()
            }
        case 2 where indexPath.row == 0:
            MarcoHaptics.selection()
            exportBackupFileNow(sourceView: tappedCell)
        case 2 where indexPath.row == 1:
            MarcoHaptics.selection()
            presentBackupFileImporter()
        case 2 where indexPath.row == 2:
            do {
                let json = try store.storage.exportBackupJson()
                UIPasteboard.general.string = json
                let message = store.isPrivacySpaceUnlocked
                    ? "公开备份（自动剥离隐私数据）已复制到剪贴板。"
                    : "备份已复制到剪贴板。"
                showMessage(title: "已导出", message: message)
            } catch {
                showMessage(title: "导出失败", message: error.localizedDescription)
            }
        case 2 where indexPath.row == 3:
            let raw = UIPasteboard.general.string ?? ""
            do {
                _ = try store.storage.importBackupJson(raw)
                store.reloadConfig()
                showMessage(title: "恢复成功", message: "已从剪贴板恢复订阅、收藏与历史记录。")
            } catch {
                showMessage(title: "恢复失败", message: error.localizedDescription)
            }
        default:
            break
        }
    }

    private func presentBackupFileImporter() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    private func presentWebDavPresetPicker(sourceView: UIView?) {
        let sheet = UIAlertController(title: "选择常用 WebDAV 预设", message: "选择模板后填入您的服务器地址与应用密码。", preferredStyle: .actionSheet)
        anchorActionSheet(sheet, to: sourceView)
        for preset in Self.webDavPresets {
            sheet.addAction(UIAlertAction(title: preset.name, style: .default) { [weak self] _ in
                self?.promptWebDavConfig(prefillUrl: preset.url.isEmpty ? nil : preset.url, hint: preset.hint)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptWebDavConfig(prefillUrl: String?, hint: String?) {
        let cfg = store.storage.loadWebDavConfig()
        let message = hint ?? "密码存入 Apple Keychain，不以明文落盘。"
        let alert = UIAlertController(title: "WebDAV 配置", message: message, preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "https://dav.example/MarcoMovie/"
            $0.text = prefillUrl ?? cfg.url
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
        }
        alert.addTextField {
            $0.placeholder = "用户名"
            $0.text = cfg.username
            $0.autocapitalizationType = .none
        }
        alert.addTextField {
            $0.placeholder = "应用密码"
            $0.text = cfg.password
            $0.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let fields = alert?.textFields, fields.count == 3 else { return }
            var next = cfg
            next.url = fields[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            next.username = fields[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            next.password = fields[2].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? self.store.storage.saveWebDavConfig(next)
            self.tableView.reloadData()
        })
        present(alert, animated: true)
    }

    private func testWebDavConnectivity() {
        guard !isTestingWebDav else { return }
        let cfg = store.storage.loadWebDavConfig()
        guard cfg.isConfigured else {
            showMessage(title: "尚未配置 WebDAV", message: "请先选择预设或填写 WebDAV 地址与账号密码。")
            return
        }

        isTestingWebDav = true
        testStatusNote = "正在连接 \(cfg.url)…"
        tableView.reloadSections(IndexSet(integer: 0), with: .none)

        Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isTestingWebDav = false
                self.tableView.reloadSections(IndexSet(integer: 0), with: .none)
            }
            let start = Date()
            do {
                let targetStr = try WebDavSyncService.resolveWebdavFileUrl(cfg.url)
                guard let url = URL(string: targetStr) else {
                    throw MarcoError.invalidFormat("无效的 WebDAV 目标地址")
                }
                var headers: [String: String] = ["Accept": "application/json,*/*;q=0.8"]
                if !cfg.username.isEmpty || !cfg.password.isEmpty {
                    let rawAuth = "\(cfg.username):\(cfg.password)"
                    let b64 = Data(rawAuth.utf8).base64EncodedString()
                    headers["Authorization"] = "Basic \(b64)"
                }
                let transport = URLSessionWebDavTransport(timeoutSeconds: 10)
                let resp = try await transport.send(method: "GET", url: url, headers: headers, body: nil)
                let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))

                if (200...299).contains(resp.statusCode) {
                    MarcoHaptics.success()
                    self.testStatusNote = "连接成功（\(ms) ms · 已检测到远端同步文件）"
                    self.showMessage(title: "WebDAV 连通正常", message: "响应耗时 \(ms) ms，已发现现有同步文件（HTTP \(resp.statusCode)）。")
                } else if resp.statusCode == 404 {
                    MarcoHaptics.success()
                    self.testStatusNote = "连接与认证通过（\(ms) ms · 首次同步将自动创建文件）"
                    self.showMessage(title: "WebDAV 连通正常", message: "认证通过（耗时 \(ms) ms），目标同步文件尚未创建，点击「立即同步」将自动生成。")
                } else if resp.statusCode == 401 || resp.statusCode == 403 {
                    MarcoHaptics.error()
                    self.testStatusNote = "认证失败（HTTP \(resp.statusCode)）：请检查账号与应用专用密码"
                    self.showMessage(title: "WebDAV 认证失败", message: "服务器返回 HTTP \(resp.statusCode)，请检查用户名及应用专用密码。")
                } else {
                    MarcoHaptics.error()
                    self.testStatusNote = "服务器响应异常（HTTP \(resp.statusCode)）"
                    self.showMessage(title: "连接异常", message: "WebDAV 服务器返回 HTTP \(resp.statusCode)。")
                }
            } catch {
                MarcoHaptics.error()
                self.testStatusNote = "连接失败：\(error.localizedDescription)"
                self.showMessage(title: "连接失败", message: error.localizedDescription)
            }
        }
    }

    private func runSyncNow() {
        syncStatusNote = "正在与 WebDAV 双向合并同步…"
        tableView.reloadData()
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let summary = try await self.store.webDavSync.syncNow()
                self.store.reloadConfig()
                self.syncStatusNote = "同步完成：\(summary.subscriptionCount) 订阅 / \(summary.favoriteCount) 收藏 / \(summary.historyCount) 历史"
                self.tableView.reloadData()
                MarcoHaptics.success()
            } catch {
                self.syncStatusNote = "同步失败：\(error.localizedDescription)"
                self.tableView.reloadData()
                MarcoHaptics.error()
            }
        }
    }

    private func startLanTransferServer() {
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let server = self.store.freshLanServer()
                _ = try await server.start(loopbackOnly: false)
                let host = LanConfigServer.discoverLanAddresses().first ?? "127.0.0.1"
                self.activeLanWebUrl = server.configureUrl(forHost: host)
                self.activeLanBindUrl = server.bindQrUrl(forHost: host)
                self.tableView.reloadData()
            } catch {
                self.showMessage(title: "启动失败", message: error.localizedDescription)
            }
        }
    }

    private func openQrBinder() {
        QrScannerViewController.present(
            from: self,
            title: "扫码绑定 WebDAV",
            subtitle: "对准电视或电脑端接收码二维码自动绑定"
        ) { [weak self] raw in
            guard let self = self,
                  let cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !cleaned.isEmpty
            else { return }

            if let parsed = WebdavBindCrypto.parseBindQrInput(cleaned) {
                self.syncStatusNote = "正在与对端执行加密绑定同步…"
                self.tableView.reloadData()
                Task { [weak self] in
                    guard let self = self else { return }
                    do {
                        let msg = try await self.store.executeBindTarget(parsed)
                        self.syncStatusNote = msg
                        self.tableView.reloadData()
                        self.showMessage(title: "扫码绑定完成", message: msg)
                    } catch {
                        self.syncStatusNote = "绑定失败：\(error.localizedDescription)"
                        self.tableView.reloadData()
                        self.showMessage(title: "扫码绑定失败", message: error.localizedDescription)
                    }
                }
            } else if let url = URL(string: cleaned), url.scheme?.lowercased() == "marcomovie" {
                Task { [weak self] in
                    guard let self = self else { return }
                    do {
                        if let msg = try await self.store.handleDeepLink(url) {
                            self.syncStatusNote = msg
                            self.tableView.reloadData()
                            self.showMessage(title: "绑定完成", message: msg)
                        } else {
                            self.showMessage(title: "已读取二维码", message: cleaned)
                        }
                    } catch {
                        self.showMessage(title: "绑定失败", message: error.localizedDescription)
                    }
                }
            } else {
                self.showMessage(title: "已读取二维码", message: cleaned)
            }
        }
    }
}

extension CloudSyncAndLanSettingsViewController: UIDocumentPickerDelegate {
    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        do {
            let data = try Self.readSecurityScopedData(from: url, maxBytes: 32 * 1024 * 1024)
            let raw = ConfigDecoder.decodeText(data).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else {
                showMessage(title: "恢复失败", message: "所选文件为空或编码格式无效。")
                return
            }
            if BackupCodec.isBackupPayload(raw) {
                _ = try store.storage.importBackupJson(raw)
                store.reloadConfig()
                showMessage(title: "恢复成功", message: "已从备份文件「\(url.lastPathComponent)」恢复订阅、收藏、观看记录与偏好设置。")
                return
            }
            let fileStem = url.deletingPathExtension().lastPathComponent
            let alert = UIAlertController(
                title: "识别为片源订阅配置",
                message: "「\(url.lastPathComponent)」不是备份归档，是否直接作为片源订阅配置导入？",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "作为订阅源导入", style: .default) { [weak self] _ in
                guard let self = self else { return }
                Task { [weak self] in
                    guard let self = self else { return }
                    do {
                        _ = try await self.store.addSubscriptionFromRawInput(
                            raw,
                            name: fileStem.isEmpty ? "本地配置" : fileStem,
                            isPrivate: self.store.isPrivacySpaceUnlocked
                        )
                        self.showMessage(title: "订阅导入成功", message: "已从本地文件导入「\(url.lastPathComponent)」。")
                    } catch {
                        self.showMessage(title: "导入失败", message: error.localizedDescription)
                    }
                }
            })
            presentAlertSafely(alert)
        } catch {
            showMessage(title: "恢复失败", message: error.localizedDescription)
        }
    }
}

// MARK: - 7. AI 观影实验室（Connectivity Test + 13 Model Presets + Ed25519 Passcode）

private final class AiRemoteModelPickerViewController: UITableViewController, UISearchResultsUpdating {
    private let instanceName: String
    private let currentMainModel: String
    private let currentFastModel: String
    private let allModels: [AiRemoteModelInfo]
    private var filteredModels: [AiRemoteModelInfo]
    private let targetSelector = UISegmentedControl(items: ["设为主模型", "设为快模型"])
    private let searchController = UISearchController(searchResultsController: nil)
    private let onSelectModel: (AiRemoteModelInfo, Bool) -> Void

    init(
        instanceName: String,
        currentMainModel: String,
        currentFastModel: String,
        models: [AiRemoteModelInfo],
        onSelectModel: @escaping (AiRemoteModelInfo, Bool) -> Void
    ) {
        self.instanceName = instanceName
        self.currentMainModel = currentMainModel
        self.currentFastModel = currentFastModel
        self.allModels = models
        self.filteredModels = models
        self.onSelectModel = onSelectModel
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = MarcoColors.canvasBackground
        navigationItem.largeTitleDisplayMode = .never
        targetSelector.selectedSegmentIndex = 0
        targetSelector.addTarget(self, action: #selector(handleTargetChanged), for: .valueChanged)
        navigationItem.titleView = targetSelector
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "关闭",
            style: .done,
            target: self,
            action: #selector(handleCloseTapped)
        )

        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "筛选模型 ID 或厂商（共 \(allModels.count) 个）"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    @objc private func handleCloseTapped() {
        dismiss(animated: true)
    }

    @objc private func handleTargetChanged() {
        tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = (searchController.searchBar.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if query.isEmpty {
            filteredModels = allModels
        } else {
            filteredModels = allModels.filter { model in
                model.id.lowercased().contains(query)
                    || model.displayName.lowercased().contains(query)
                    || model.ownedBy.lowercased().contains(query)
            }
        }
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        let targetText = targetSelector.selectedSegmentIndex == 0 ? "主模型" : "轻量快模型（fastModel）"
        return "\(instanceName) · 轻点将模型设为\(targetText)（\(filteredModels.count)/\(allModels.count)）"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(filteredModels.count, 1)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard !filteredModels.isEmpty else {
            let empty = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            empty.backgroundColor = MarcoColors.cardSurface
            empty.selectionStyle = .none
            empty.textLabel?.text = "无匹配模型"
            empty.textLabel?.textColor = MarcoColors.secondaryText
            empty.detailTextLabel?.text = "请调整搜索关键词"
            empty.detailTextLabel?.textColor = MarcoColors.tertiaryText
            return empty
        }
        let info = filteredModels[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = MarcoColors.cardSurface
        cell.textLabel?.text = info.id
        cell.textLabel?.font = MarcoTypography.monospacedDigits(size: 14, weight: .medium, textStyle: .body)
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.textLabel?.numberOfLines = 2
        var parts: [String] = []
        if info.displayName != info.id && !info.displayName.isEmpty {
            parts.append(info.displayName)
        }
        if !info.ownedBy.isEmpty {
            parts.append(info.ownedBy)
        }
        cell.detailTextLabel?.text = parts.isEmpty ? nil : parts.joined(separator: " · ")
        cell.detailTextLabel?.font = MarcoTypography.caption
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        let activeTargetModel = targetSelector.selectedSegmentIndex == 0 ? currentMainModel : currentFastModel
        cell.accessoryType = (info.id == activeTargetModel) ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < filteredModels.count else { return }
        let chosen = filteredModels[indexPath.row]
        let isFastTarget = (targetSelector.selectedSegmentIndex == 1)
        MarcoHaptics.selection()
        let callback = onSelectModel
        if searchController.isActive {
            searchController.isActive = false
        }
        dismiss(animated: true) {
            callback(chosen, isFastTarget)
        }
    }
}

// MARK: - AI Subscription Account Quota Card Cell (Native iOS Inset-Grouped)

private final class AiSubscriptionQuotaCardCell: UITableViewCell {
    static let reuseIdentifier = "AiSubscriptionQuotaCardCell"

    private let iconBadge = UIView()
    private let iconView = UIImageView()
    private let nameLabel = UILabel()
    private let planBadgeLabel = UILabel()
    private let accountLabel = UILabel()
    private let refreshButton = UIButton(type: .system)
    private let refreshSpinner = UIActivityIndicatorView(style: .medium)
    private let metricsStack = UIStackView()
    private let noteLabel = UILabel()
    private var onRefreshTapped: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupHierarchy() {
        selectionStyle = .none
        backgroundColor = MarcoColors.cardSurface
        accessibilityIdentifier = "marco.settings.ai.quota_card"

        iconBadge.translatesAutoresizingMaskIntoConstraints = false
        iconBadge.layer.cornerCurve = .continuous
        iconBadge.layer.cornerRadius = 10
        iconBadge.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconBadge.addSubview(iconView)

        nameLabel.font = UIFont.systemFont(ofSize: 15.5, weight: .semibold)
        nameLabel.textColor = MarcoColors.primaryText
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        planBadgeLabel.font = UIFont.systemFont(ofSize: 11.0, weight: .bold)
        planBadgeLabel.textColor = MarcoColors.accentTint
        planBadgeLabel.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
        planBadgeLabel.layer.cornerCurve = .continuous
        planBadgeLabel.layer.cornerRadius = 9
        planBadgeLabel.clipsToBounds = true
        planBadgeLabel.textAlignment = .center
        planBadgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        planBadgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let titleRow = UIStackView(arrangedSubviews: [nameLabel, planBadgeLabel, UIView()])
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = 6

        accountLabel.font = UIFont.systemFont(ofSize: 12.0, weight: .regular)
        accountLabel.textColor = MarcoColors.secondaryText
        accountLabel.lineBreakMode = .byTruncatingMiddle

        let titleCol = UIStackView(arrangedSubviews: [titleRow, accountLabel])
        titleCol.axis = .vertical
        titleCol.spacing = 2

        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        refreshButton.setTitle("刷新", for: .normal)
        refreshButton.setImage(
            MarcoSymbols.image("arrow.clockwise", pointSize: 11.0, weight: .semibold)?.withRenderingMode(.alwaysTemplate),
            for: .normal
        )
        refreshButton.titleLabel?.font = UIFont.systemFont(ofSize: 12.0, weight: .semibold)
        refreshButton.tintColor = MarcoColors.accentTint
        refreshButton.setTitleColor(MarcoColors.accentTint, for: .normal)
        refreshButton.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.12)
        refreshButton.layer.cornerCurve = .continuous
        refreshButton.layer.cornerRadius = 13
        refreshButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 10)
        refreshButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -2, bottom: 0, right: 2)
        refreshButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: 2, bottom: 0, right: -2)
        refreshButton.setContentHuggingPriority(.required, for: .horizontal)
        refreshButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        refreshButton.addTarget(self, action: #selector(handleRefreshTap), for: .touchUpInside)

        refreshSpinner.translatesAutoresizingMaskIntoConstraints = false
        refreshSpinner.hidesWhenStopped = true
        refreshSpinner.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
        refreshSpinner.color = MarcoColors.accentTint

        let headerRow = UIStackView(arrangedSubviews: [iconBadge, titleCol, refreshButton, refreshSpinner])
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 10

        metricsStack.translatesAutoresizingMaskIntoConstraints = false
        metricsStack.axis = .vertical
        metricsStack.spacing = 9

        noteLabel.translatesAutoresizingMaskIntoConstraints = false
        noteLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .regular)
        noteLabel.textColor = MarcoColors.tertiaryText
        noteLabel.numberOfLines = 0

        let rootStack = UIStackView(arrangedSubviews: [headerRow, metricsStack, noteLabel])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.axis = .vertical
        rootStack.spacing = 11
        contentView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            iconBadge.widthAnchor.constraint(equalToConstant: 36),
            iconBadge.heightAnchor.constraint(equalToConstant: 36),
            iconView.centerXAnchor.constraint(equalTo: iconBadge.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13),
        ])
    }

    func configure(
        instance: AiProviderInstance,
        credentialSummary: String,
        snapshot: AiSubscriptionQuotaSnapshot?,
        isUnlocked: Bool,
        isLoading: Bool,
        errorNote: String?,
        onRefresh: @escaping () -> Void
    ) {
        onRefreshTapped = onRefresh

        let symbolName: String
        switch instance.authMode {
        case .localNoAuth: symbolName = "desktopcomputer"
        case .codexOAuth, .claudeOAuth, .geminiOAuth, .kimiOAuth, .oauth: symbolName = "sparkles"
        case .githubCopilotDeviceFlow: symbolName = "chevron.left.forwardslash.chevron.right"
        case .openRouterOAuth: symbolName = "network"
        case .apiKey: symbolName = "key.fill"
        }
        iconView.image = MarcoSymbols.image(symbolName, pointSize: 16.5, weight: .semibold, hierarchicalColor: MarcoColors.accentTint)

        let displayName = instance.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "未命名 AI 实例"
            : instance.name
        nameLabel.text = isUnlocked ? displayName : "订阅额度已锁定"

        let planText = isUnlocked
            ? ((snapshot?.planLabel.isEmpty == false) ? (snapshot?.planLabel ?? "") : instance.authMode.displayLabelZh)
            : "需解锁"
        planBadgeLabel.text = "  \(planText)  "
        planBadgeLabel.isHidden = planText.isEmpty

        if !isUnlocked {
            accountLabel.text = "输入 Ed25519 口令解锁后自动同步订阅账号与剩余额度"
        } else if let acct = snapshot?.accountLabel, !acct.isEmpty {
            accountLabel.text = "\(acct) · \(credentialSummary)"
        } else {
            let modelPart = instance.model.isEmpty ? "未设模型" : instance.model
            accountLabel.text = "\(modelPart) · \(credentialSummary)"
        }

        refreshButton.isHidden = !isUnlocked || isLoading
        if isUnlocked && isLoading {
            refreshSpinner.startAnimating()
        } else {
            refreshSpinner.stopAnimating()
        }

        for sub in metricsStack.arrangedSubviews {
            metricsStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        if isUnlocked, let snap = snapshot {
            if let primary = snap.primaryWindow {
                metricsStack.addArrangedSubview(makeWindowProgressView(primary))
            }
            if let secondary = snap.secondaryWindow {
                metricsStack.addArrangedSubview(makeWindowProgressView(secondary))
            }
            if let credits = snap.creditsSummary, !credits.isEmpty {
                metricsStack.addArrangedSubview(makeInfoPillRow(symbol: "creditcard.fill", text: credits))
            }
            if let rate = snap.rateLimitSummary, !rate.isEmpty, snap.primaryWindow == nil {
                metricsStack.addArrangedSubview(makeInfoPillRow(symbol: "gauge", text: rate))
            }
        }
        metricsStack.isHidden = metricsStack.arrangedSubviews.isEmpty

        if !isUnlocked {
            noteLabel.text = "支持 ChatGPT (Codex) / GitHub Copilot / OpenRouter / DeepSeek 实时订阅额度与余额展示"
            noteLabel.textColor = MarcoColors.tertiaryText
        } else if let err = errorNote, !err.isEmpty {
            noteLabel.text = err
            noteLabel.textColor = UIColor.systemOrange
        } else if isLoading {
            noteLabel.text = "正在同步订阅账号实时额度…"
            noteLabel.textColor = MarcoColors.secondaryText
        } else if let snap = snapshot {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "HH:mm"
            let timeStr = df.string(from: Date(timeIntervalSince1970: TimeInterval(snap.fetchedAtUnix)))
            noteLabel.text = "\(snap.statusNote) · \(timeStr) 更新"
            noteLabel.textColor = MarcoColors.tertiaryText
        } else {
            noteLabel.text = "轻点右上角「刷新」查询当前订阅账号剩余额度与周期重置时间"
            noteLabel.textColor = MarcoColors.tertiaryText
        }
    }

    private func makeWindowProgressView(_ window: AiSubscriptionQuotaWindow) -> UIView {
        let box = UIView()
        let titleLbl = UILabel()
        titleLbl.font = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        titleLbl.textColor = MarcoColors.primaryText
        titleLbl.text = window.label

        let detailLbl = UILabel()
        detailLbl.font = UIFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .semibold)
        detailLbl.textAlignment = .right
        detailLbl.text = window.detailText.isEmpty ? "剩余 \(Int(window.remainingPercent.rounded()))%" : window.detailText

        let remainingRatio = CGFloat(min(1.0, max(0.0, window.remainingPercent / 100.0)))
        let barColor: UIColor
        if window.remainingPercent <= 15.0 {
            barColor = UIColor.systemRed
        } else if window.remainingPercent <= 35.0 {
            barColor = UIColor.systemOrange
        } else {
            barColor = MarcoColors.success
        }
        detailLbl.textColor = barColor

        let header = UIStackView(arrangedSubviews: [titleLbl, detailLbl])
        header.translatesAutoresizingMaskIntoConstraints = false
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 8

        let track = UIView()
        track.translatesAutoresizingMaskIntoConstraints = false
        track.backgroundColor = UIColor.tertiarySystemFill
        track.layer.cornerCurve = .continuous
        track.layer.cornerRadius = 3.5
        track.clipsToBounds = true

        let fill = UIView()
        fill.translatesAutoresizingMaskIntoConstraints = false
        fill.backgroundColor = barColor
        fill.layer.cornerCurve = .continuous
        fill.layer.cornerRadius = 3.5
        track.addSubview(fill)

        box.addSubview(header)
        box.addSubview(track)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: box.topAnchor),
            header.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: box.trailingAnchor),

            track.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 5),
            track.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            track.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            track.heightAnchor.constraint(equalToConstant: 7),
            track.bottomAnchor.constraint(equalTo: box.bottomAnchor),

            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: max(0.02, remainingRatio)),
        ])
        return box
    }

    private func makeInfoPillRow(symbol: String, text: String) -> UIView {
        let pill = UIView()
        pill.backgroundColor = MarcoColors.subtleFill
        pill.layer.cornerCurve = .continuous
        pill.layer.cornerRadius = 10

        let iv = UIImageView()
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.contentMode = .scaleAspectFit
        iv.image = MarcoSymbols.image(symbol, pointSize: 13.0, weight: .semibold, hierarchicalColor: MarcoColors.accentTint)

        let lbl = UILabel()
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.font = UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        lbl.textColor = MarcoColors.primaryText
        lbl.numberOfLines = 0
        lbl.text = text

        pill.addSubview(iv)
        pill.addSubview(lbl)

        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
            iv.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 16),
            iv.heightAnchor.constraint(equalToConstant: 16),

            lbl.topAnchor.constraint(equalTo: pill.topAnchor, constant: 8),
            lbl.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -8),
            lbl.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
            lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
        ])
        return pill
    }

    @objc private func handleRefreshTap() {
        MarcoHaptics.selection()
        onRefreshTapped?()
    }
}

public final class AiLabSettingsViewController: MarcoBaseSettingsTableController {
    private let onDismissed: (() -> Void)?
    private var isFetchingQuota = false
    private var quotaErrorNote: String?
    private var quotaTask: Task<Void, Never>?

    public init(
        store: AppStateStore = .shared,
        onDismissed: (() -> Void)? = nil
    ) {
        self.onDismissed = onDismissed
        super.init(pageTitle: "AI 观影实验室", store: store)
    }

    deinit {
        quotaTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(AiSubscriptionQuotaCardCell.self, forCellReuseIdentifier: AiSubscriptionQuotaCardCell.reuseIdentifier)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoPrivacyDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoStateDidChange,
            object: nil
        )
        if presentingViewController != nil, navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "完成",
                style: .done,
                target: self,
                action: #selector(handleModalDoneTapped)
            )
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshQuotaIfStale(force: false)
    }

    @objc private func handleModalDoneTapped() {
        let cb = onDismissed
        dismiss(animated: true) {
            cb?()
        }
    }

    @objc private func handleStateOrPrivacyDidChange() {
        guard isViewLoaded else { return }
        tableView.reloadData()
        refreshQuotaIfStale(force: false)
    }

    override func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default))
        presentAlertSafely(alert)
    }

    private func resolvedActiveInstance() -> AiProviderInstance {
        let saved = store.storage.aiProviderInstances()
        let activeId = store.storage.aiConfig().activeProfileId
        if let matched = saved.first(where: { $0.id == activeId }) {
            return matched
        }
        return saved.first ?? store.aiService.activeProviderInstance()
    }

    private func refreshQuotaIfStale(force: Bool) {
        guard store.isAiLabUnlocked, !store.isPrivacySpaceUnlocked, !isFetchingQuota else { return }
        let active = resolvedActiveInstance()
        guard active.authMode == .localNoAuth || store.aiService.hasUsableCredentials(for: active) else {
            return
        }
        if !force, let cached = store.aiService.cachedQuotaSnapshot(forInstanceId: active.id) {
            let age = Int64(Date().timeIntervalSince1970) - cached.fetchedAtUnix
            if age >= 0 && age < 60 {
                return
            }
        }
        quotaTask?.cancel()
        isFetchingQuota = true
        quotaErrorNote = nil
        if isViewLoaded {
            tableView.reloadData()
        }
        quotaTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                _ = try await self.store.aiService.fetchSubscriptionQuota(
                    for: active,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                await MainActor.run {
                    self.isFetchingQuota = false
                    self.quotaErrorNote = nil
                    if self.isViewLoaded {
                        self.tableView.reloadData()
                    }
                }
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                await MainActor.run {
                    self.isFetchingQuota = false
                    self.quotaErrorNote = "额度同步失败：\(msg)"
                    if self.isViewLoaded {
                        self.tableView.reloadData()
                    }
                }
            }
        }
    }

    private func enabledFeatureSummary(for cfg: AiConfig) -> String {
        guard cfg.enabled else {
            return "AI 总开关未开启 · 含智能弹幕猎手 / 字幕猎手 / 精译策略"
        }
        let toggles: [Bool] = [
            cfg.nlSearchEnabled,
            cfg.danmuMatchEnabled,
            cfg.subtitleTranslateEnabled,
            cfg.autoOverwriteIncompleteSubtitles,
            cfg.spoilerFreeRecapEnabled,
            cfg.moodCurationEnabled,
            cfg.smartDiagnosticsEnabled,
        ]
        let onCount = toggles.filter { $0 }.count
        return "已启用 \(onCount)/\(toggles.count) 项能力 · 智能弹幕 / 字幕猎手 / 精译策略"
    }

    // MARK: - UITableViewDataSource

    public override func numberOfSections(in tableView: UITableView) -> Int { 4 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "通行证与总控"
        case 1: return "当前账号与订阅额度"
        case 2: return "观影智能能力与工坊"
        case 3: return "本地用量统计"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            guard store.isPrivacySpaceUnlocked else { return nil }
            return "隐私空间安全硬熔断生效中：当前处于隐私空间，所有外部 AI 联网请求已被强制拦截。"
        }
        return nil
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let unlocked = store.isAiLabUnlocked
        switch section {
        case 0: return unlocked ? 2 : 1
        case 1: return 2
        case 2: return 2
        case 3: return (unlocked && store.storage.aiUsage().totalTokens > 0) ? 2 : 1
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let unlocked = store.isAiLabUnlocked
        let cfg = store.storage.aiConfig()

        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                let sub: String
                if unlocked {
                    let subject = store.cachedAiLabClaims?.subject ?? "AI Lab"
                    let expiryPart: String = {
                        if let exp = store.cachedAiLabClaims?.expiresAtUnix, exp > 0 {
                            let df = DateFormatter()
                            df.locale = Locale(identifier: "en_US_POSIX")
                            df.dateFormat = "yyyy-MM-dd"
                            return " · 有效至 \(df.string(from: Date(timeIntervalSince1970: TimeInterval(exp))))"
                        }
                        return " · 永久有效"
                    }()
                    sub = "已通过 Ed25519 验签（\(subject)\(expiryPart)）· 点击更换或清除口令"
                } else {
                    sub = "请先粘贴官方签发的 MMAILAB1.<payload>.<signature> 口令进行离线验签解锁"
                }
                return makeSubtitleCell(
                    title: unlocked ? "AI 实验室已解锁" : "输入 Ed25519 口令解锁",
                    subtitle: sub,
                    accessory: .disclosureIndicator
                )
            }
            return makeToggleCell(
                title: "启用 AI 观影能力",
                subtitle: cfg.enabled ? "总开关已开启，搜索、字幕与弹幕增强即时生效" : "关闭后将暂停所有 AI 自动辅助调用",
                isOn: cfg.enabled
            ) { [weak self] on in
                guard let self = self else { return }
                var next = self.store.storage.aiConfig()
                next.enabled = on
                self.store.storage.saveAiConfig(next)
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadData()
            }

        case 1:
            let active = resolvedActiveInstance()
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(
                    withIdentifier: AiSubscriptionQuotaCardCell.reuseIdentifier,
                    for: indexPath
                ) as! AiSubscriptionQuotaCardCell
                let snap = store.aiService.cachedQuotaSnapshot(forInstanceId: active.id)
                cell.configure(
                    instance: active,
                    credentialSummary: aiCredentialSummary(for: active),
                    snapshot: snap,
                    isUnlocked: unlocked,
                    isLoading: isFetchingQuota,
                    errorNote: quotaErrorNote
                ) { [weak self] in
                    self?.refreshQuotaIfStale(force: true)
                }
                return cell
            }
            let totalInst = max(1, store.storage.aiProviderInstances().count)
            let instName = active.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "默认实例" : active.name
            let cell = makeSubtitleCell(
                title: "AI 模型与账号配置",
                subtitle: unlocked
                    ? "当前：\(instName)（共 \(totalInst) 个实例 · \(AiService.presets.count) 组预设与 OAuth 订阅）"
                    : "输入 Ed25519 口令解锁后管理多实例、\(AiService.presets.count) 组预设与 OAuth 订阅",
                accessory: .disclosureIndicator
            )
            cell.accessibilityIdentifier = "marco.settings.ai.portal.configuration"
            if !unlocked { applyAiLockedRowAppearance(to: cell) }
            return cell

        case 2:
            if indexPath.row == 0 {
                let cell = makeSubtitleCell(
                    title: "AI 智能功能中心",
                    subtitle: unlocked
                        ? enabledFeatureSummary(for: cfg)
                        : "输入 Ed25519 口令解锁后管理观影能力开关与智能弹幕 / 字幕猎手",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.ai.portal.features"
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            }
            let cell = makeSubtitleCell(
                title: "AI 多格式智能造源工坊",
                subtitle: unlocked
                    ? "上传 .zip/.py/.js/.json/.txt/.m3u/.md · 6 路测速合成导入"
                    : "输入 Ed25519 口令解锁后可用 · 多格式解析、6 路测速合成导入",
                accessory: .disclosureIndicator
            )
            cell.accessibilityIdentifier = "marco.settings.ai.portal.workshop"
            if !unlocked { applyAiLockedRowAppearance(to: cell) }
            return cell

        default:
            if indexPath.row == 0 {
                let usage = store.storage.aiUsage()
                let c = makeValueCell(
                    title: "本月累计消耗 Tokens",
                    detail: "\(usage.totalTokens)（\(usage.requestCount) 次请求）"
                )
                c.selectionStyle = .none
                return c
            }
            let resetCell = makeValueCell(title: "重置本月本地用量计数", detail: "", accessory: .none)
            resetCell.textLabel?.textColor = MarcoColors.destructive
            return resetCell
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        if indexPath.section == 0 && indexPath.row == 0 {
            promptAiLabPasscodeUnlock()
            return
        }

        guard store.isAiLabUnlocked else {
            if indexPath.section != 3 {
                promptAiLabPasscodeUnlock()
            }
            return
        }

        switch (indexPath.section, indexPath.row) {
        case (1, 0):
            refreshQuotaIfStale(force: true)
        case (1, 1):
            let vc = AiConfigurationSubpageViewController(store: store)
            navigationController?.pushViewController(vc, animated: true)
        case (2, 0):
            let vc = AiFeaturesSubpageViewController(store: store)
            navigationController?.pushViewController(vc, animated: true)
        case (2, 1):
            let vc = AiSourceWorkshopViewController(store: store)
            navigationController?.pushViewController(vc, animated: true)
        case (3, 1):
            let alert = UIAlertController(
                title: "重置本月本地用量计数？",
                message: "仅清空本机累计 Token 与请求次数统计，不影响远端订阅账户额度。",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "重置", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                let old = self.store.storage.aiUsage()
                self.store.storage.saveAiUsage(AiUsageSummary(monthKey: old.monthKey))
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadData()
            })
            presentAlertSafely(alert)
        default:
            break
        }
    }
}

public final class AiConfigurationSubpageViewController: MarcoBaseSettingsTableController, ASWebAuthenticationPresentationContextProviding {
    private struct PendingPkceContext {
        let request: AiPkceAuthorizationRequest
        let instanceId: String
        let termsConfirmed: Bool
    }

    private var isTestingAi = false
    private var aiTestNote = "点击向当前实例发送真实连通性探测请求"
    private var isFetchingModels = false
    private var modelsStatusNote = "从当前实例调用 GET /models 拉取可用模型"
    private var oauthStatusNote = "支持官方 PKCE / 设备码，及第三方订阅账号登录"
    private var isFetchingQuota = false
    private var quotaErrorNote: String?
    private var quotaTask: Task<Void, Never>?
    private var activeAuthSession: ASWebAuthenticationSession?
    private var codexLoopbackServer: AiOAuthLoopbackCallbackServer?
    private var pendingPkceFlow: PendingPkceContext?
    private var deviceCodePollTask: Task<Void, Never>?
    private var activeDeviceFlowProvider: AiOAuthProviderKind?
    private let onDismissed: (() -> Void)?

    public init(
        store: AppStateStore = .shared,
        onDismissed: (() -> Void)? = nil
    ) {
        self.onDismissed = onDismissed
        super.init(pageTitle: "AI 模型与账号配置", store: store)
    }

    deinit {
        quotaTask?.cancel()
        deviceCodePollTask?.cancel()
        activeAuthSession?.cancel()
        codexLoopbackServer?.stop()
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(AiSubscriptionQuotaCardCell.self, forCellReuseIdentifier: AiSubscriptionQuotaCardCell.reuseIdentifier)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoPrivacyDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoStateDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOAuthCallbackNotification(_:)),
            name: AppStateStore.aiOAuthCallbackNotification,
            object: nil
        )
        if presentingViewController != nil, navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "完成",
                style: .done,
                target: self,
                action: #selector(handleModalDoneTapped)
            )
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshQuota(force: false)
    }

    @objc private func handleModalDoneTapped() {
        let cb = onDismissed
        dismiss(animated: true) {
            cb?()
        }
    }

    @objc private func handleStateOrPrivacyDidChange() {
        guard isViewLoaded else { return }
        tableView.reloadData()
    }

    private func refreshQuota(force: Bool) {
        guard store.isAiLabUnlocked, !store.isPrivacySpaceUnlocked, !isFetchingQuota else { return }
        let active = resolvedActiveInstance()
        guard active.authMode == .localNoAuth || store.aiService.hasUsableCredentials(for: active) else {
            return
        }
        if !force, let cached = store.aiService.cachedQuotaSnapshot(forInstanceId: active.id) {
            let age = Int64(Date().timeIntervalSince1970) - cached.fetchedAtUnix
            if age >= 0 && age < 60 {
                return
            }
        }
        quotaTask?.cancel()
        isFetchingQuota = true
        quotaErrorNote = nil
        if isViewLoaded {
            tableView.reloadData()
        }
        quotaTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                _ = try await self.store.aiService.fetchSubscriptionQuota(
                    for: active,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                await MainActor.run {
                    self.isFetchingQuota = false
                    self.quotaErrorNote = nil
                    if self.isViewLoaded {
                        self.tableView.reloadData()
                    }
                }
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                await MainActor.run {
                    self.isFetchingQuota = false
                    self.quotaErrorNote = "额度同步失败：\(msg)"
                    if self.isViewLoaded {
                        self.tableView.reloadData()
                    }
                }
            }
        }
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        if let window = view.window {
            return window
        }
        let sceneWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        return sceneWindow ?? UIWindow()
    }

    // MARK: - Instance Helpers

    private func loadAllInstances() -> [AiProviderInstance] {
        let saved = store.storage.aiProviderInstances()
        if !saved.isEmpty {
            return saved
        }
        return [store.aiService.activeProviderInstance()]
    }

    private func resolvedActiveInstance(from instances: [AiProviderInstance]? = nil) -> AiProviderInstance {
        let list = instances ?? loadAllInstances()
        let activeId = store.storage.aiConfig().activeProfileId
        if let matched = list.first(where: { $0.id == activeId }) {
            return matched
        }
        return list.first ?? store.aiService.activeProviderInstance()
    }

    private func upsertInstance(
        _ instance: AiProviderInstance,
        makeActive: Bool = true,
        enableAiIfReady: Bool = false
    ) {
        guard store.isAiLabUnlocked else {
            promptPasscodeUnlock()
            return
        }
        var copy = instance
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if copy.createdAtMs <= 0 { copy.createdAtMs = nowMs }
        copy.updatedAtMs = nowMs

        var list = store.storage.aiProviderInstances()
        if let idx = list.firstIndex(where: { $0.id == copy.id }) {
            list[idx] = copy
        } else {
            list.append(copy)
        }
        store.storage.saveAiProviderInstances(list)

        if makeActive {
            var cfg = store.storage.aiConfig()
            cfg.activeProfileId = copy.id
            cfg.authMode = copy.authMode
            cfg.protocolType = copy.protocolType
            cfg.baseUrl = copy.baseUrl
            cfg.model = copy.model
            cfg.fastModel = copy.fastModel
            if enableAiIfReady && store.aiService.hasUsableCredentials(for: copy) {
                cfg.enabled = true
                cfg.subtitleTranslateEnabled = true
            }
            store.storage.saveAiConfig(cfg)
        }
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        tableView.reloadData()
        if makeActive {
            refreshQuota(force: true)
        }
    }

    private func switchActiveInstance(to instance: AiProviderInstance) {
        guard store.isAiLabUnlocked else {
            promptPasscodeUnlock()
            return
        }
        var cfg = store.storage.aiConfig()
        cfg.activeProfileId = instance.id
        cfg.authMode = instance.authMode
        cfg.protocolType = instance.protocolType
        cfg.baseUrl = instance.baseUrl
        cfg.model = instance.model
        cfg.fastModel = instance.fastModel
        store.storage.saveAiConfig(cfg)
        aiTestNote = "点击向当前实例发送真实连通性探测请求"
        modelsStatusNote = "从当前实例调用 GET /models 拉取可用模型"
        quotaErrorNote = nil
        MarcoHaptics.selection()
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        tableView.reloadData()
        refreshQuota(force: false)
    }

    private func deleteInstance(_ instance: AiProviderInstance) {
        guard store.isAiLabUnlocked else {
            promptPasscodeUnlock()
            return
        }
        store.storage.clearAiCredentials(forInstanceId: instance.id)
        store.aiService.oauthCoordinator.clearSessionCache(forInstanceId: instance.id)
        store.aiService.clearQuotaCache(forInstanceId: instance.id)
        let list = store.storage.aiProviderInstances().filter { $0.id != instance.id }
        store.storage.saveAiProviderInstances(list)

        var cfg = store.storage.aiConfig()
        if cfg.activeProfileId == instance.id || list.isEmpty {
            if let next = list.first {
                cfg.activeProfileId = next.id
                cfg.authMode = next.authMode
                cfg.protocolType = next.protocolType
                cfg.baseUrl = next.baseUrl
                cfg.model = next.model
                cfg.fastModel = next.fastModel
            } else {
                cfg.activeProfileId = ""
            }
            store.storage.saveAiConfig(cfg)
        }
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        tableView.reloadData()
    }

    override func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default))
        presentAlertSafely(alert)
    }

    private func credentialSummary(for instance: AiProviderInstance) -> String {
        aiCredentialSummary(for: instance)
    }

    private func promptPasscodeUnlock() {
        promptAiLabPasscodeUnlock(
            onBeforeClear: { [weak self] in
                self?.cancelActiveDeviceCodePoll(showNotice: false)
            }
        )
    }

    // MARK: - UITableViewDataSource

    public override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "服务实例列表"
        case 1: return "当前订阅额度与凭据"
        case 2: return "接口与模型参数（\(AiService.presets.count) 组预设）"
        case 3: return "一键订阅与 OAuth 登录"
        case 4: return "连通性检测与维护"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            guard store.isPrivacySpaceUnlocked else { return nil }
            return "隐私空间安全硬熔断生效中：当前处于隐私空间，所有外部 AI 联网请求与订阅授权已被强制拦截。"
        }
        if section == 3 && store.isAiLabUnlocked {
            return "OpenRouter 与 GitHub Copilot 采用官方公开授权；第三方订阅登录需先确认服务商条款与账号风险，所有密钥与令牌仅保存在本机系统 Keychain。"
        }
        return nil
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let unlocked = store.isAiLabUnlocked
        switch section {
        case 0: return unlocked ? (loadAllInstances().count + 1) : 1
        case 1: return 2
        case 2: return 5
        case 3: return 3
        case 4: return 2
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let unlocked = store.isAiLabUnlocked
        let instances = loadAllInstances()
        let active = resolvedActiveInstance(from: instances)

        switch indexPath.section {
        case 0:
            guard unlocked else {
                let cell = makeSubtitleCell(
                    title: "多实例配置已锁定",
                    subtitle: "输入 Ed25519 口令解锁后即可管理多个 BYOK、本地模型与 OAuth 订阅实例",
                    accessory: .disclosureIndicator
                )
                applyAiLockedRowAppearance(to: cell)
                return cell
            }
            if indexPath.row < instances.count {
                let inst = instances[indexPath.row]
                let isActive = (inst.id == active.id)
                let modelPart = inst.model.isEmpty ? "未设模型" : inst.model
                let credPart = credentialSummary(for: inst)
                let cell = makeSubtitleCell(
                    title: inst.name.isEmpty ? "未命名 AI 实例" : inst.name,
                    subtitle: "\(inst.authMode.displayLabelZh) · \(modelPart) · \(credPart)",
                    accessory: isActive ? .checkmark : .none
                )
                if isActive {
                    cell.textLabel?.textColor = MarcoColors.accentTint
                }
                return cell
            }
            let addCell = makeValueCell(title: "新增 AI 服务实例", detail: "BYOK / 本地 / OAuth", accessory: .disclosureIndicator)
            addCell.textLabel?.textColor = MarcoColors.accentTint
            return addCell

        case 1:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(
                    withIdentifier: AiSubscriptionQuotaCardCell.reuseIdentifier,
                    for: indexPath
                ) as! AiSubscriptionQuotaCardCell
                let snap = store.aiService.cachedQuotaSnapshot(forInstanceId: active.id)
                cell.configure(
                    instance: active,
                    credentialSummary: credentialSummary(for: active),
                    snapshot: snap,
                    isUnlocked: unlocked,
                    isLoading: isFetchingQuota,
                    errorNote: quotaErrorNote
                ) { [weak self] in
                    self?.refreshQuota(force: true)
                }
                return cell
            }
            let credTitle = active.authMode.isOAuthMode ? "OAuth 令牌状态（Keychain）" : "API Key（按实例隔离 Keychain）"
            let cell = makeValueCell(
                title: credTitle,
                detail: unlocked ? credentialSummary(for: active) : "需先解锁",
                accessory: .disclosureIndicator
            )
            if !unlocked { applyAiLockedRowAppearance(to: cell) }
            return cell

        case 2:
            switch indexPath.row {
            case 0:
                let matchedPreset = AiService.presets.first(where: { $0.id == active.presetId })?.name
                    ?? AiService.presets.first(where: { !$0.defaultBaseUrl.isEmpty && $0.defaultBaseUrl == active.baseUrl })?.name
                    ?? "自定义 / 选择预设"
                let cell = makeValueCell(
                    title: "服务商预设（\(AiService.presets.count) 家）",
                    detail: unlocked ? matchedPreset : "需先解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            case 1:
                let resolvedUrl = active.resolvedBaseUrlString()
                let urlPreview = resolvedUrl.isEmpty ? "未填接口地址" : resolvedUrl
                let modelPreview = active.model.isEmpty ? "未设主模型" : active.model
                let fastPreview = active.fastModel.isEmpty ? "快模型跟随主模型" : "快模型 \(active.fastModel)"
                let cell = makeSubtitleCell(
                    title: "接口地址与模型（\(active.name)）",
                    subtitle: unlocked ? "\(urlPreview)\n主模型：\(modelPreview) · \(fastPreview)" : "输入 Ed25519 口令解锁后配置",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            case 2:
                let cell = makeSubtitleCell(
                    title: isFetchingModels ? "正在拉取模型列表（GET /models）…" : "拉取模型列表（GET /models）",
                    subtitle: unlocked ? modelsStatusNote : "输入 Ed25519 口令解锁后可用",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            case 3:
                let cell = makeToggleCell(
                    title: "OpenAI 兼容接口自动补全 /v1 后缀",
                    subtitle: unlocked
                        ? "当前生效地址：\(active.resolvedBaseUrlString().isEmpty ? "未填写" : active.resolvedBaseUrlString())"
                        : "需先输入 Ed25519 口令解锁",
                    isOn: unlocked && active.appendV1Suffix
                ) { [weak self] on in
                    guard let self = self else { return }
                    guard self.store.isAiLabUnlocked else {
                        self.tableView.reloadData()
                        self.promptPasscodeUnlock()
                        return
                    }
                    var next = self.resolvedActiveInstance()
                    next.appendV1Suffix = on
                    self.upsertInstance(next, makeActive: true)
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell

            default:
                let uaText = active.customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
                let cell = makeValueCell(
                    title: "自定义 User-Agent",
                    detail: unlocked ? (uaText.isEmpty ? "系统默认" : uaText) : "需先解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            }

        case 3:
            switch indexPath.row {
            case 0:
                let cell = makeSubtitleCell(
                    title: "OpenRouter PKCE 一键授权",
                    subtitle: unlocked ? "官方 PKCE 浏览器授权签发独立密钥，零中转（iOS 12+ 兼容）" : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            case 1:
                let copilotTitle = activeDeviceFlowProvider == .githubCopilot
                    ? "GitHub Copilot 设备码登录（等待授权中…点此取消）"
                    : "GitHub Copilot 设备码登录"
                let cell = makeSubtitleCell(
                    title: copilotTitle,
                    subtitle: unlocked
                        ? (activeDeviceFlowProvider == .githubCopilot ? oauthStatusNote : "官方 RFC 8628 设备码登录已有 GitHub Copilot 订阅")
                        : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            default:
                let subTitle = activeDeviceFlowProvider == .kimi
                    ? "第三方订阅账号登录（Kimi 授权等待中…点此取消）"
                    : "第三方订阅账号登录（Kimi / ChatGPT(Codex) / Claude / Gemini）"
                let cell = makeSubtitleCell(
                    title: subTitle,
                    subtitle: unlocked
                        ? (activeDeviceFlowProvider == .kimi ? oauthStatusNote : "实验性订阅 OAuth，登录前须阅读并确认条款与账号风险提示")
                        : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            }

        default:
            if indexPath.row == 0 {
                let cell = makeSubtitleCell(
                    title: isTestingAi ? "正在测试 AI 接口连通性…" : "测试 AI 接口连通性",
                    subtitle: unlocked ? aiTestNote : "输入 Ed25519 口令解锁后可用",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            }
            let cell = makeValueCell(
                title: "清除当前实例凭据 / 删除实例",
                detail: unlocked ? active.name : "需先解锁",
                accessory: .disclosureIndicator
            )
            if unlocked {
                cell.textLabel?.textColor = MarcoColors.destructive
            } else {
                applyAiLockedRowAppearance(to: cell)
            }
            return cell
        }
    }

    public override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        guard store.isAiLabUnlocked, indexPath.section == 0 else { return false }
        let instances = loadAllInstances()
        return indexPath.row < instances.count && instances.count > 1
    }

    public override func tableView(
        _ tableView: UITableView,
        commit editingStyle: UITableViewCell.EditingStyle,
        forRowAt indexPath: IndexPath
    ) {
        guard editingStyle == .delete, store.isAiLabUnlocked, indexPath.section == 0 else { return }
        let instances = loadAllInstances()
        guard indexPath.row < instances.count else { return }
        deleteInstance(instances[indexPath.row])
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        guard store.isAiLabUnlocked else {
            promptPasscodeUnlock()
            return
        }

        let tappedCell = tableView.cellForRow(at: indexPath)
        let instances = loadAllInstances()
        let active = resolvedActiveInstance(from: instances)

        switch indexPath.section {
        case 0:
            if indexPath.row < instances.count {
                switchActiveInstance(to: instances[indexPath.row])
            } else {
                presentAddInstanceSheet(sourceView: tappedCell)
            }

        case 1:
            if indexPath.row == 0 {
                refreshQuota(force: true)
            } else {
                if active.authMode == .localNoAuth {
                    showMessage(title: "本地免密钥实例", message: "本地回环模型（如 Ollama / LM Studio）无需 API Key，可直接填写模型名或拉取模型列表。")
                } else if active.authMode.isOAuthMode {
                    presentOAuthCredentialActionSheet(for: active, sourceView: tappedCell)
                } else {
                    promptApiKey(for: active)
                }
            }

        case 2:
            switch indexPath.row {
            case 0:
                presentPresetPicker(for: active, creatingNewInstance: false, sourceView: tappedCell)
            case 1:
                promptModelEndpoints(for: active)
            case 2:
                fetchRemoteModels(for: active)
            case 4:
                promptCustomUserAgent(for: active)
            default:
                break
            }

        case 3:
            switch indexPath.row {
            case 0:
                startOpenRouterPkceFlow()
            case 1:
                if activeDeviceFlowProvider == .githubCopilot {
                    cancelActiveDeviceCodePoll(showNotice: true)
                } else {
                    startDeviceCodeFlow(for: .githubCopilot, termsConfirmed: false)
                }
            default:
                if activeDeviceFlowProvider == .kimi {
                    cancelActiveDeviceCodePoll(showNotice: true)
                } else {
                    presentThirdPartySubscriptionPicker(sourceView: tappedCell)
                }
            }

        default:
            if indexPath.row == 0 {
                testAiConnectivity(for: active)
            } else {
                presentClearOrDeleteInstanceSheet(for: active, sourceView: tappedCell)
            }
        }
    }

    // MARK: - Layer 2: Multi-Instance Creation, Presets, BYOK, GET /models & Connectivity Test

    private func presentAddInstanceSheet(sourceView: UIView?) {
        let sheet = UIAlertController(
            title: "新增 AI 服务实例",
            message: "支持同时配置多组 BYOK API、本地推理或 OAuth 订阅实例，随时一键切换。",
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)
        sheet.addAction(UIAlertAction(title: "从 \(AiService.presets.count) 家服务商预设新增（BYOK / 本地）", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.presentPresetPicker(for: nil, creatingNewInstance: true, sourceView: sourceView)
        })
        sheet.addAction(UIAlertAction(title: "新增自定义兼容接口（OpenAI / Anthropic / Gemini）", style: .default) { [weak self] _ in
            self?.promptCreateCustomProtocolInstance(sourceView: sourceView)
        })
        sheet.addAction(UIAlertAction(title: "通过 OpenRouter PKCE 新增", style: .default) { [weak self] _ in
            self?.startOpenRouterPkceFlow()
        })
        sheet.addAction(UIAlertAction(title: "通过 GitHub Copilot 设备码新增", style: .default) { [weak self] _ in
            self?.startDeviceCodeFlow(for: .githubCopilot, termsConfirmed: false)
        })
        sheet.addAction(UIAlertAction(title: "通过第三方订阅 OAuth 新增", style: .default) { [weak self] _ in
            self?.presentThirdPartySubscriptionPicker(sourceView: sourceView)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptCreateCustomProtocolInstance(sourceView: UIView?) {
        let sheet = UIAlertController(title: "选择自定义实例接口协议", message: nil, preferredStyle: .actionSheet)
        anchorActionSheet(sheet, to: sourceView)
        let protocols: [(AiApiProtocol, String)] = [
            (.openaiCompatible, "OpenAI 兼容协议（/chat/completions）"),
            (.anthropicMessages, "Anthropic Messages 协议（/v1/messages）"),
            (.geminiGenerateContent, "Google Gemini 协议（generateContent）"),
        ]
        for (proto, title) in protocols {
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self = self else { return }
                let newInst = AiProviderInstance(
                    id: "custom_\(UUID().uuidString.prefix(8).lowercased())",
                    name: "自定义 \(proto == .openaiCompatible ? "OpenAI" : (proto == .anthropicMessages ? "Anthropic" : "Gemini"))",
                    presetId: "custom",
                    protocolType: proto,
                    authMode: .apiKey,
                    baseUrl: "",
                    model: "",
                    fastModel: "",
                    appendV1Suffix: proto == .openaiCompatible
                )
                self.upsertInstance(newInst, makeActive: true)
                self.promptModelEndpoints(for: newInst)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentAlertSafely(sheet)
    }

    private func presentPresetPicker(
        for targetInstance: AiProviderInstance?,
        creatingNewInstance: Bool,
        sourceView: UIView?
    ) {
        let sheet = UIAlertController(
            title: creatingNewInstance ? "选择预设创建实例（\(AiService.presets.count) 家）" : "切换服务商预设（\(AiService.presets.count) 家）",
            message: nil,
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)
        for preset in AiService.presets {
            sheet.addAction(UIAlertAction(title: "\(preset.name) · \(preset.authMode.displayLabelZh)", style: .default) { [weak self] _ in
                guard let self = self else { return }
                if creatingNewInstance {
                    let id = "\(preset.id)_\(UUID().uuidString.prefix(6).lowercased())"
                    let created = AiProviderInstance(
                        id: id,
                        name: preset.name,
                        presetId: preset.id,
                        protocolType: preset.protocolType,
                        authMode: preset.authMode,
                        baseUrl: preset.defaultBaseUrl,
                        model: preset.defaultModel,
                        fastModel: preset.defaultFastModel,
                        appendV1Suffix: preset.protocolType == .openaiCompatible,
                        oauthProviderId: AiOAuthProviderKind.from(authMode: preset.authMode, providerId: preset.id)?.rawValue ?? ""
                    )
                    self.upsertInstance(created, makeActive: true, enableAiIfReady: preset.authMode == .localNoAuth)
                } else {
                    var updated = targetInstance ?? self.resolvedActiveInstance()
                    updated.name = preset.name
                    updated.presetId = preset.id
                    updated.protocolType = preset.protocolType
                    updated.authMode = preset.authMode
                    if !preset.defaultBaseUrl.isEmpty { updated.baseUrl = preset.defaultBaseUrl }
                    if !preset.defaultModel.isEmpty { updated.model = preset.defaultModel }
                    updated.fastModel = preset.defaultFastModel
                    updated.oauthProviderId = AiOAuthProviderKind.from(authMode: preset.authMode, providerId: preset.id)?.rawValue ?? ""
                    self.upsertInstance(updated, makeActive: true, enableAiIfReady: preset.authMode == .localNoAuth)
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentAlertSafely(sheet)
    }

    private func promptApiKey(for instance: AiProviderInstance) {
        let existingHasKey = !store.storage.aiSecret(forProfileId: instance.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let alert = UIAlertController(
            title: "配置 API Key（\(instance.name)）",
            message: "密钥按实例隔离加密存储于系统 Keychain，不随 WebDAV 导出。",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = existingHasKey ? "已配置密钥（留空点保存可清空）" : "输入 API Key"
            $0.isSecureTextEntry = true
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let key = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? self.store.storage.setAiSecret(key, forProfileId: instance.id)
            var next = instance
            if !key.isEmpty && (next.baseUrl.isEmpty || next.model.isEmpty),
               let fallbackPreset = AiService.presets.first(where: { $0.id == "deepseek" }) ?? AiService.presets.first
            {
                if next.baseUrl.isEmpty { next.baseUrl = fallbackPreset.defaultBaseUrl }
                if next.model.isEmpty { next.model = fallbackPreset.defaultModel }
                if next.fastModel.isEmpty { next.fastModel = fallbackPreset.defaultFastModel }
                next.protocolType = fallbackPreset.protocolType
                next.authMode = .apiKey
            }
            self.upsertInstance(next, makeActive: true, enableAiIfReady: !key.isEmpty)
        })
        present(alert, animated: true)
    }

    private func promptModelEndpoints(for instance: AiProviderInstance) {
        let alert = UIAlertController(
            title: "编辑实例与模型配置",
            message: "支持自定义名称、Base URL、主模型及轻量快模型。",
            preferredStyle: .alert
        )
        alert.addTextField { $0.placeholder = "实例名称"; $0.text = instance.name }
        alert.addTextField {
            $0.placeholder = "Base URL"
            $0.text = instance.baseUrl
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addTextField {
            $0.placeholder = "主模型名称（如 deepseek-chat / gpt-4o-mini）"
            $0.text = instance.model
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addTextField {
            $0.placeholder = "轻量快模型（选填，留空跟随主模型）"
            $0.text = instance.fastModel
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let fields = alert?.textFields, fields.count == 4 else { return }
            var next = instance
            let trimmedName = fields[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmedName.isEmpty { next.name = trimmedName }
            next.baseUrl = fields[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            next.model = fields[2].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            next.fastModel = fields[3].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.upsertInstance(next, makeActive: true, enableAiIfReady: true)
        })
        presentAlertSafely(alert)
    }

    private func promptCustomUserAgent(for instance: AiProviderInstance) {
        let alert = UIAlertController(
            title: "自定义 User-Agent",
            message: "留空使用默认 User-Agent；部分自建网关或中转服务可按需指定。",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "留空使用默认"
            $0.text = instance.customUserAgent
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            var next = instance
            next.customUserAgent = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.upsertInstance(next, makeActive: true)
        })
        present(alert, animated: true)
    }

    private func fetchRemoteModels(for instance: AiProviderInstance) {
        guard !isFetchingModels else { return }
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 外部请求均被拦截。")
            return
        }
        isFetchingModels = true
        modelsStatusNote = "正在向 \(instance.name) 拉取模型列表（GET /models）…"
        tableView.reloadData()

        Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isFetchingModels = false
                if self.isViewLoaded {
                    self.tableView.reloadData()
                }
            }
            do {
                let models = try await self.store.aiService.fetchModels(
                    for: instance,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                guard !models.isEmpty else {
                    self.modelsStatusNote = "服务端未返回可用模型列表"
                    self.showMessage(title: "模型列表为空", message: "当前接口返回了空的模型列表，您也可以手动填写模型名称。")
                    return
                }
                self.modelsStatusNote = "已拉取 \(models.count) 个可用模型 · 点此重新选择"
                MarcoHaptics.success()
                let picker = AiRemoteModelPickerViewController(
                    instanceName: instance.name,
                    currentMainModel: instance.model,
                    currentFastModel: instance.fastModel,
                    models: models
                ) { [weak self] chosen, isFastTarget in
                    guard let self = self else { return }
                    var updated = self.resolvedActiveInstance()
                    if isFastTarget {
                        updated.fastModel = chosen.id
                    } else {
                        updated.model = chosen.id
                    }
                    self.upsertInstance(updated, makeActive: true, enableAiIfReady: true)
                }
                MarcoModalPresenter.present(
                    picker,
                    from: self,
                    options: MarcoModalOptions(
                        detents: [.medium, .large],
                        preferredFormSheetSize: CGSize(width: 520, height: 600),
                        wrapInNavigationController: true
                    )
                )
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.modelsStatusNote = "拉取失败：\(msg)"
                MarcoHaptics.error()
                self.showMessage(title: "拉取模型列表失败", message: msg)
            }
        }
    }

    private func testAiConnectivity(for instance: AiProviderInstance) {
        guard !isTestingAi else { return }
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，为保护观影隐私所有 AI 外部请求均被拦截。")
            return
        }

        isTestingAi = true
        aiTestNote = "正在向 \(instance.name) 发送连通性探测请求…"
        tableView.reloadData()

        Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isTestingAi = false
                if self.isViewLoaded {
                    self.tableView.reloadData()
                }
            }
            do {
                let res = try await self.store.aiService.testConnectivity(
                    for: instance,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                let preview = AiService.redactSecret(res.replyPreview)
                self.aiTestNote = "连通正常（\(res.latencyMs) ms · \(res.resolvedModel) · \(preview)）"
                MarcoHaptics.success()
                self.showMessage(
                    title: "AI 接口连通正常",
                    message: "实例：\(res.instanceName)\n响应耗时：\(res.latencyMs) ms\n模型：\(res.resolvedModel)\n返回：\(preview)"
                )
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.aiTestNote = "测试失败：\(msg)"
                MarcoHaptics.error()
                self.showMessage(title: "AI 连通性测试失败", message: msg)
            }
        }
    }

    private func presentOAuthCredentialActionSheet(for instance: AiProviderInstance, sourceView: UIView?) {
        let provider = AiOAuthProviderKind.from(authMode: instance.authMode, providerId: instance.oauthProviderId)
        let sheet = UIAlertController(
            title: "OAuth 凭据管理（\(instance.name)）",
            message: "状态：\(credentialSummary(for: instance))",
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)
        if let provider {
            sheet.addAction(UIAlertAction(title: "重新登录 / 刷新授权（\(provider.displayNameZh)）", style: .default) { [weak self] _ in
                self?.launchOAuthFlow(for: provider, existingInstance: instance)
            })
        }
        sheet.addAction(UIAlertAction(title: "改用手动 API Key（BYOK）", style: .default) { [weak self] _ in
            self?.promptApiKey(for: instance)
        })
        sheet.addAction(UIAlertAction(title: "清除该实例 OAuth 令牌与密钥", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.store.storage.clearAiCredentials(forInstanceId: instance.id)
            self.store.aiService.oauthCoordinator.clearSessionCache(forInstanceId: instance.id)
            var cleared = instance
            cleared.accountLabel = ""
            self.upsertInstance(cleared, makeActive: true)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func presentClearOrDeleteInstanceSheet(for instance: AiProviderInstance, sourceView: UIView?) {
        let instances = loadAllInstances()
        let sheet = UIAlertController(
            title: "管理实例「\(instance.name)」",
            message: "清除凭据会立即从系统 Keychain 移除该实例的 API Key 与 OAuth 令牌。",
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)
        sheet.addAction(UIAlertAction(title: "仅清除本实例 Keychain 凭据", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.store.storage.clearAiCredentials(forInstanceId: instance.id)
            self.store.aiService.oauthCoordinator.clearSessionCache(forInstanceId: instance.id)
            var cleared = instance
            cleared.accountLabel = ""
            self.upsertInstance(cleared, makeActive: true)
            self.showMessage(title: "已清除凭据", message: "已从本机系统 Keychain 移除「\(instance.name)」的密钥与 OAuth 令牌。")
        })
        if instances.count > 1 {
            sheet.addAction(UIAlertAction(title: "删除此 AI 服务实例", style: .destructive) { [weak self] _ in
                self?.deleteInstance(instance)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    // MARK: - Layer 2: OAuth PKCE (ASWebAuthenticationSession iOS 12+) & RFC 8628 Device Code + Terms Risk Gate

    private func ensureOAuthInstance(
        for provider: AiOAuthProviderKind,
        existingInstance: AiProviderInstance? = nil,
        customClientId: String? = nil,
        termsAcceptedAtMs: Int64? = nil
    ) -> AiProviderInstance {
        let list = store.storage.aiProviderInstances()
        var target: AiProviderInstance
        if let existing = existingInstance {
            target = existing
        } else if let matched = list.first(where: { $0.oauthProviderId == provider.rawValue || $0.authMode == provider.authMode }) {
            target = matched
        } else {
            target = AiProviderInstance(
                id: "oauth_\(provider.rawValue)_\(UUID().uuidString.prefix(6).lowercased())",
                name: provider.displayNameZh,
                presetId: provider.defaultPresetId,
                protocolType: provider.defaultProtocol,
                authMode: provider.authMode,
                baseUrl: provider.defaultBaseUrl,
                model: provider.defaultModel,
                fastModel: provider.defaultFastModel,
                appendV1Suffix: provider.defaultProtocol == .openaiCompatible && provider != .codex,
                oauthProviderId: provider.rawValue
            )
        }
        target.authMode = provider.authMode
        target.oauthProviderId = provider.rawValue
        if provider == .codex {
            target.appendV1Suffix = false
            let lowerBase = target.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowerBase.isEmpty || lowerBase == "https://api.openai.com/v1" || lowerBase == "https://api.openai.com" {
                target.baseUrl = provider.defaultBaseUrl
            }
        }
        if target.baseUrl.isEmpty { target.baseUrl = provider.defaultBaseUrl }
        if target.model.isEmpty { target.model = provider.defaultModel }
        if target.fastModel.isEmpty { target.fastModel = provider.defaultFastModel }
        if let cid = customClientId?.trimmingCharacters(in: .whitespacesAndNewlines) {
            target.oauthClientId = cid
        }
        if let acceptedMs = termsAcceptedAtMs, acceptedMs > 0 {
            target.oauthTermsAcceptedAtMs = acceptedMs
        }
        upsertInstance(target, makeActive: true)
        return target
    }

    private func launchOAuthFlow(
        for provider: AiOAuthProviderKind,
        existingInstance: AiProviderInstance? = nil
    ) {
        guard store.isAiLabUnlocked else {
            promptPasscodeUnlock()
            return
        }
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 订阅登录与外部请求均被拦截。")
            return
        }
        if provider.requiresTermsRiskConfirmation {
            presentTermsRiskConfirmation(for: provider, existingInstance: existingInstance)
        } else if provider.isDeviceFlow {
            startDeviceCodeFlow(for: provider, existingInstance: existingInstance, termsConfirmed: false)
        } else {
            startPkceFlow(for: provider, existingInstance: existingInstance, customClientId: nil, termsConfirmed: false)
        }
    }

    private func presentThirdPartySubscriptionPicker(sourceView: UIView?) {
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 订阅登录与外部请求均被拦截。")
            return
        }
        let sheet = UIAlertController(
            title: "第三方订阅账号登录",
            message: "请选择要授权的订阅服务（登录前将展示条款与账号风险确认）",
            preferredStyle: .actionSheet
        )
        anchorActionSheet(sheet, to: sourceView)
        let thirdPartyProviders: [AiOAuthProviderKind] = [.kimi, .codex, .claude, .gemini]
        for provider in thirdPartyProviders {
            let flowHint = provider.isDeviceFlow ? "设备码" : "PKCE 授权"
            sheet.addAction(UIAlertAction(title: "\(provider.displayNameZh)（\(flowHint)）", style: .default) { [weak self] _ in
                self?.presentTermsRiskConfirmation(for: provider, existingInstance: nil)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func presentTermsRiskConfirmation(
        for provider: AiOAuthProviderKind,
        existingInstance: AiProviderInstance?
    ) {
        let alert = UIAlertController(
            title: "条款与账号风险确认 · \(provider.displayNameZh)",
            message: provider.termsRiskWarningZh,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "我已知悉风险并继续", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let acceptedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
            let instance = self.ensureOAuthInstance(
                for: provider,
                existingInstance: existingInstance,
                termsAcceptedAtMs: acceptedAtMs
            )
            if provider.isDeviceFlow {
                self.startDeviceCodeFlow(for: provider, existingInstance: instance, termsConfirmed: true)
            } else {
                self.promptThirdPartyPkceLaunchOptions(for: provider, instance: instance)
            }
        })
        presentAlertSafely(alert)
    }

    private func promptThirdPartyPkceLaunchOptions(
        for provider: AiOAuthProviderKind,
        instance: AiProviderInstance
    ) {
        let alert = UIAlertController(
            title: "\(provider.displayNameZh) PKCE 登录",
            message: "可直接使用默认配置一键打开浏览器授权，或按需填写自定义 Client ID；若浏览器未自动跳转回应用，也可选择手动粘贴回调 URL。",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "自定义 Client ID（留空使用内置默认）"
            $0.text = instance.oauthClientId
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "打开浏览器一键授权（PKCE）", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let customCid = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let updated = self.ensureOAuthInstance(
                for: provider,
                existingInstance: instance,
                customClientId: customCid,
                termsAcceptedAtMs: max(instance.oauthTermsAcceptedAtMs, Int64(Date().timeIntervalSince1970 * 1000))
            )
            self.startPkceFlow(
                for: provider,
                existingInstance: updated,
                customClientId: customCid.isEmpty ? nil : customCid,
                termsConfirmed: true
            )
        })
        alert.addAction(UIAlertAction(title: "打开授权页并手动粘贴回调 URL", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let customCid = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let updated = self.ensureOAuthInstance(
                for: provider,
                existingInstance: instance,
                customClientId: customCid,
                termsAcceptedAtMs: max(instance.oauthTermsAcceptedAtMs, Int64(Date().timeIntervalSince1970 * 1000))
            )
            self.startManualCallbackPkceFlow(
                for: provider,
                instance: updated,
                customClientId: customCid.isEmpty ? nil : customCid,
                termsConfirmed: true
            )
        })
        presentAlertSafely(alert)
    }

    private func startOpenRouterPkceFlow() {
        launchOAuthFlow(for: .openRouter, existingInstance: nil)
    }

    private func startPkceFlow(
        for provider: AiOAuthProviderKind,
        existingInstance: AiProviderInstance?,
        customClientId: String?,
        termsConfirmed: Bool
    ) {
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 订阅登录与外部请求均被拦截。")
            return
        }
        let instance = ensureOAuthInstance(
            for: provider,
            existingInstance: existingInstance,
            customClientId: customClientId,
            termsAcceptedAtMs: termsConfirmed ? Int64(Date().timeIntervalSince1970 * 1000) : nil
        )
        do {
            let pkceReq = try store.aiService.oauthCoordinator.buildPkceRequest(
                provider: provider,
                callbackUrl: provider.defaultCallbackUrl,
                clientId: customClientId ?? (instance.oauthClientId.isEmpty ? nil : instance.oauthClientId),
                termsRiskConfirmed: termsConfirmed,
                isPrivateSpace: store.isPrivacySpaceUnlocked
            )
            pendingPkceFlow = PendingPkceContext(
                request: pkceReq,
                instanceId: instance.id,
                termsConfirmed: termsConfirmed
            )
            codexLoopbackServer?.stop()
            codexLoopbackServer = nil
            if provider == .codex {
                let bridge = AiOAuthLoopbackCallbackServer(
                    port: AiOAuthCoordinator.codexLoopbackPort,
                    redirectToAppScheme: "marcomovie://oauth/callback"
                ) { [weak self] callbackURL in
                    DispatchQueue.main.async {
                        guard let self = self, let pending = self.pendingPkceFlow,
                              pending.request.state == pkceReq.state
                        else { return }
                        self.pendingPkceFlow = nil
                        self.activeAuthSession?.cancel()
                        self.activeAuthSession = nil
                        self.codexLoopbackServer?.stop()
                        self.codexLoopbackServer = nil
                        self.completePendingPkceCallback(
                            url: callbackURL,
                            request: pending.request,
                            instanceId: pending.instanceId,
                            termsConfirmed: pending.termsConfirmed
                        )
                    }
                }
                if bridge.start() {
                    codexLoopbackServer = bridge
                }
            }
            activeAuthSession?.cancel()
            let authSession = ASWebAuthenticationSession(
                url: pkceReq.authorizationUrl,
                callbackURLScheme: pkceReq.callbackScheme
            ) { [weak self] callbackURL, error in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.activeAuthSession = nil
                    self.codexLoopbackServer?.stop()
                    self.codexLoopbackServer = nil
                    if let url = callbackURL {
                        guard self.pendingPkceFlow?.request.state == pkceReq.state else { return }
                        self.pendingPkceFlow = nil
                        self.completePendingPkceCallback(
                            url: url,
                            request: pkceReq,
                            instanceId: instance.id,
                            termsConfirmed: termsConfirmed
                        )
                        return
                    }
                    // If the loopback callback server already captured and consumed the code, do not prompt again.
                    guard self.pendingPkceFlow?.request.state == pkceReq.state else { return }
                    if let authErr = error as? ASWebAuthenticationSessionError,
                       authErr.code == .canceledLogin
                    {
                        self.pendingPkceFlow = nil
                        return
                    }
                    let errMsg = AiService.redactSecret(error?.localizedDescription ?? "未收到 OAuth 回调地址")
                    self.promptManualCallbackFallback(
                        title: "\(provider.displayNameZh) 浏览器回调未完成",
                        message: provider == .codex
                            ? "\(errMsg)\n\n如果浏览器已跳转到 localhost:1455 回调页，可复制地址栏完整 URL（或 Codex auth.json）粘贴到下方完成登录。"
                            : "\(errMsg)\n\n如果您已在浏览器中获得完整回调 URL，可直接粘贴到下方完成授权。",
                        request: pkceReq,
                        instanceId: instance.id,
                        termsConfirmed: termsConfirmed
                    )
                }
            }
            authSession.presentationContextProvider = self
            authSession.prefersEphemeralWebBrowserSession = false
            activeAuthSession = authSession
            if !authSession.start() {
                activeAuthSession = nil
                promptManualCallbackFallback(
                    title: "无法启动系统认证会话",
                    message: "请点击下方按钮在 Safari 中打开授权页，完成后粘贴回调 URL。",
                    request: pkceReq,
                    instanceId: instance.id,
                    termsConfirmed: termsConfirmed
                )
            }
        } catch {
            showMessage(title: "无法发起 OAuth 授权", message: AiService.redactSecret(error.localizedDescription))
        }
    }

    private func startManualCallbackPkceFlow(
        for provider: AiOAuthProviderKind,
        instance: AiProviderInstance,
        customClientId: String?,
        termsConfirmed: Bool
    ) {
        do {
            let pkceReq = try store.aiService.oauthCoordinator.buildPkceRequest(
                provider: provider,
                callbackUrl: provider.defaultCallbackUrl,
                clientId: customClientId ?? (instance.oauthClientId.isEmpty ? nil : instance.oauthClientId),
                termsRiskConfirmed: termsConfirmed,
                isPrivateSpace: store.isPrivacySpaceUnlocked
            )
            pendingPkceFlow = PendingPkceContext(
                request: pkceReq,
                instanceId: instance.id,
                termsConfirmed: termsConfirmed
            )
            codexLoopbackServer?.stop()
            codexLoopbackServer = nil
            if provider == .codex {
                let bridge = AiOAuthLoopbackCallbackServer(
                    port: AiOAuthCoordinator.codexLoopbackPort,
                    redirectToAppScheme: "marcomovie://oauth/callback"
                ) { [weak self] callbackURL in
                    DispatchQueue.main.async {
                        guard let self = self, let pending = self.pendingPkceFlow,
                              pending.request.state == pkceReq.state
                        else { return }
                        self.pendingPkceFlow = nil
                        self.codexLoopbackServer?.stop()
                        self.codexLoopbackServer = nil
                        self.completePendingPkceCallback(
                            url: callbackURL,
                            request: pending.request,
                            instanceId: pending.instanceId,
                            termsConfirmed: pending.termsConfirmed
                        )
                    }
                }
                if bridge.start() {
                    codexLoopbackServer = bridge
                }
            }
            UIApplication.shared.open(pkceReq.authorizationUrl, options: [:], completionHandler: nil)
            promptManualCallbackFallback(
                title: "粘贴 \(provider.displayNameZh) 回调 URL",
                message: provider == .codex
                    ? "已在浏览器打开授权页面。登录完成后若未自动返回应用，请复制浏览器地址栏完整的 http://localhost:1455/auth/callback?code=... 链接（或粘贴 Codex auth.json）到下方即可完成登录。"
                    : "已在浏览器打开授权页面。登录完成后，将包含 code 与 state 的完整回调 URL 粘贴到下方即可完成本地换取令牌。",
                request: pkceReq,
                instanceId: instance.id,
                termsConfirmed: termsConfirmed
            )
        } catch {
            showMessage(title: "无法构建授权链接", message: AiService.redactSecret(error.localizedDescription))
        }
    }

    private func promptManualCallbackFallback(
        title: String,
        message: String,
        request: AiPkceAuthorizationRequest,
        instanceId: String,
        termsConfirmed: Bool
    ) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = request.provider == .codex
                ? "http://localhost:1455/auth/callback?code=... 或 auth.json"
                : "marcomovie://oauth/callback?code=...&state=..."
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "在浏览器重新打开授权页", style: .default) { [weak self] _ in
            UIApplication.shared.open(request.authorizationUrl, options: [:], completionHandler: nil)
            self?.promptManualCallbackFallback(
                title: title,
                message: message,
                request: request,
                instanceId: instanceId,
                termsConfirmed: termsConfirmed
            )
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.pendingPkceFlow = nil
            self?.codexLoopbackServer?.stop()
            self?.codexLoopbackServer = nil
        })
        alert.addAction(UIAlertAction(title: "提交回调完成授权", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty else {
                self.showMessage(title: "回调内容为空", message: "请粘贴包含 code 参数的完整回调 URL。")
                return
            }
            self.pendingPkceFlow = nil
            self.codexLoopbackServer?.stop()
            self.codexLoopbackServer = nil
            if request.provider == .codex {
                self.completeManualCodexCallback(
                    rawInput: raw,
                    request: request,
                    instanceId: instanceId,
                    termsConfirmed: termsConfirmed
                )
                return
            }
            guard let url = URL(string: raw) else {
                self.showMessage(title: "回调地址无效", message: "请粘贴包含 code 参数的完整回调 URL。")
                return
            }
            self.completePendingPkceCallback(
                url: url,
                request: request,
                instanceId: instanceId,
                termsConfirmed: termsConfirmed
            )
        })
        presentAlertSafely(alert)
    }

    private func completeManualCodexCallback(
        rawInput: String,
        request: AiPkceAuthorizationRequest,
        instanceId: String,
        termsConfirmed: Bool
    ) {
        oauthStatusNote = "正在与 \(request.provider.displayNameZh) 交换本地授权令牌…"
        tableView.reloadData()
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let bundle = try await self.store.aiService.oauthCoordinator.completeManualCodexInput(
                    rawInput,
                    pendingRequest: request,
                    instanceId: instanceId,
                    termsRiskConfirmed: termsConfirmed,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                self.applyCompletedOAuthTokenBundle(
                    bundle,
                    provider: request.provider,
                    instanceId: instanceId,
                    termsConfirmed: termsConfirmed
                )
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.oauthStatusNote = "授权失败：\(msg)"
                MarcoHaptics.error()
                self.tableView.reloadData()
                self.showMessage(title: "\(request.provider.displayNameZh) 授权失败", message: msg)
            }
        }
    }

    @objc private func handleOAuthCallbackNotification(_ note: Notification) {
        let callbackUrl: URL? = (note.object as? URL)
            ?? (note.userInfo?["url"] as? URL)
            ?? ((note.userInfo?["url"] as? String).flatMap(URL.init(string:)))
        guard let url = callbackUrl, let pending = pendingPkceFlow else { return }
        pendingPkceFlow = nil
        activeAuthSession?.cancel()
        activeAuthSession = nil
        codexLoopbackServer?.stop()
        codexLoopbackServer = nil
        completePendingPkceCallback(
            url: url,
            request: pending.request,
            instanceId: pending.instanceId,
            termsConfirmed: pending.termsConfirmed
        )
    }

    private func completePendingPkceCallback(
        url: URL,
        request: AiPkceAuthorizationRequest,
        instanceId: String,
        termsConfirmed: Bool
    ) {
        oauthStatusNote = "正在与 \(request.provider.displayNameZh) 交换本地授权令牌…"
        tableView.reloadData()
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let bundle = try await self.store.aiService.oauthCoordinator.completePkceAuthorization(
                    request: request,
                    callbackUrl: url,
                    instanceId: instanceId,
                    termsRiskConfirmed: termsConfirmed,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                self.applyCompletedOAuthTokenBundle(
                    bundle,
                    provider: request.provider,
                    instanceId: instanceId,
                    termsConfirmed: termsConfirmed
                )
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.oauthStatusNote = "授权失败：\(msg)"
                MarcoHaptics.error()
                self.tableView.reloadData()
                self.showMessage(title: "\(request.provider.displayNameZh) 授权失败", message: msg)
            }
        }
    }

    private func startDeviceCodeFlow(
        for provider: AiOAuthProviderKind,
        existingInstance: AiProviderInstance? = nil,
        termsConfirmed: Bool
    ) {
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 订阅登录与外部请求均被拦截。")
            return
        }
        cancelActiveDeviceCodePoll(showNotice: false)
        let instance = ensureOAuthInstance(
            for: provider,
            existingInstance: existingInstance,
            termsAcceptedAtMs: termsConfirmed ? Int64(Date().timeIntervalSince1970 * 1000) : nil
        )
        activeDeviceFlowProvider = provider
        oauthStatusNote = "正在向 \(provider.displayNameZh) 申请一次性设备授权码…"
        tableView.reloadData()

        deviceCodePollTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let deviceSession = try await self.store.aiService.oauthCoordinator.requestDeviceCode(
                    provider: provider,
                    clientId: instance.oauthClientId.isEmpty ? nil : instance.oauthClientId,
                    termsRiskConfirmed: termsConfirmed,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                guard !Task.isCancelled else { return }
                self.oauthStatusNote = "等待 \(provider.displayNameZh) 授权中 · 授权码：\(deviceSession.userCode)"
                self.tableView.reloadData()
                self.presentDeviceCodeAlert(deviceSession: deviceSession, provider: provider)

                let bundle = try await self.store.aiService.oauthCoordinator.pollDeviceCodeToken(
                    session: deviceSession,
                    instanceId: instance.id,
                    termsRiskConfirmed: termsConfirmed,
                    isPrivateSpace: self.store.isPrivacySpaceUnlocked
                )
                guard !Task.isCancelled else { return }
                self.activeDeviceFlowProvider = nil
                self.deviceCodePollTask = nil
                self.applyCompletedOAuthTokenBundle(
                    bundle,
                    provider: provider,
                    instanceId: instance.id,
                    termsConfirmed: termsConfirmed
                )
            } catch is CancellationError {
                self.activeDeviceFlowProvider = nil
                self.deviceCodePollTask = nil
                self.oauthStatusNote = "已取消设备码授权"
                if self.isViewLoaded {
                    self.tableView.reloadData()
                }
            } catch {
                self.activeDeviceFlowProvider = nil
                self.deviceCodePollTask = nil
                let msg = AiService.redactSecret(error.localizedDescription)
                self.oauthStatusNote = "设备码登录失败：\(msg)"
                MarcoHaptics.error()
                if self.isViewLoaded {
                    self.tableView.reloadData()
                    self.showMessage(title: "\(provider.displayNameZh) 设备码登录失败", message: msg)
                }
            }
        }
    }

    private func presentDeviceCodeAlert(
        deviceSession: AiDeviceCodeSession,
        provider: AiOAuthProviderKind
    ) {
        let targetUri = deviceSession.verificationUriComplete.isEmpty
            ? deviceSession.verificationUri
            : deviceSession.verificationUriComplete
        let alert = UIAlertController(
            title: "\(provider.displayNameZh) 设备码授权",
            message: "请在浏览器中打开：\n\(deviceSession.verificationUri)\n\n并输入一次性授权码：\n\(deviceSession.userCode)\n\n本页将在后台自动等待授权完成，无需重复操作。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "复制授权码并打开浏览器", style: .default) { _ in
            UIPasteboard.general.string = deviceSession.userCode
            if let url = URL(string: targetUri) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        })
        alert.addAction(UIAlertAction(title: "仅复制授权码", style: .default) { _ in
            UIPasteboard.general.string = deviceSession.userCode
        })
        alert.addAction(UIAlertAction(title: "取消授权", style: .cancel) { [weak self] _ in
            self?.cancelActiveDeviceCodePoll(showNotice: false)
        })
        presentAlertSafely(alert)
    }

    private func cancelActiveDeviceCodePoll(showNotice: Bool) {
        deviceCodePollTask?.cancel()
        deviceCodePollTask = nil
        let hadActive = activeDeviceFlowProvider != nil
        activeDeviceFlowProvider = nil
        if hadActive {
            oauthStatusNote = "已取消设备码授权"
            if isViewLoaded {
                tableView.reloadData()
            }
            if showNotice {
                showMessage(title: "已取消授权", message: "设备码后台轮询已停止。")
            }
        }
    }

    private func applyCompletedOAuthTokenBundle(
        _ bundle: AiOAuthTokenBundle,
        provider: AiOAuthProviderKind,
        instanceId: String,
        termsConfirmed: Bool
    ) {
        let instances = loadAllInstances()
        var target = instances.first(where: { $0.id == instanceId })
            ?? ensureOAuthInstance(for: provider)
        if !bundle.accountLabel.isEmpty {
            target.accountLabel = bundle.accountLabel
        }
        if !bundle.apiBaseUrlOverride.isEmpty {
            target.baseUrl = bundle.apiBaseUrlOverride
        }
        if provider == .codex {
            target.appendV1Suffix = false
            let lowerBase = target.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowerBase.isEmpty || lowerBase == "https://api.openai.com/v1" || lowerBase == "https://api.openai.com" {
                target.baseUrl = AiOAuthCoordinator.codexBackendBaseUrl
            }
            let legacyPlaceholderModels: Set<String> = ["", "gpt-4o-mini", "gpt-4o", "o3-mini"]
            if legacyPlaceholderModels.contains(target.model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                target.model = provider.defaultModel
            }
            if legacyPlaceholderModels.contains(target.fastModel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                target.fastModel = provider.defaultFastModel
            }
        }
        if termsConfirmed && target.oauthTermsAcceptedAtMs <= 0 {
            target.oauthTermsAcceptedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        }
        upsertInstance(target, makeActive: true, enableAiIfReady: true)
        oauthStatusNote = "\(provider.displayNameZh) 授权成功 · 令牌已存入系统 Keychain"
        MarcoHaptics.success()
        let acctSuffix = target.accountLabel.isEmpty ? "" : "\n账号：\(target.accountLabel)"
        showMessage(
            title: "\(provider.displayNameZh) 授权成功",
            message: "已切换至「\(target.name)」并启用 AI 观影能力，令牌仅保存在本机系统 Keychain。\(acctSuffix)"
        )
    }
}

public final class AiFeaturesSubpageViewController: MarcoBaseSettingsTableController {
    private let onDismissed: (() -> Void)?
    private var isHuntingDanmu: Bool = false
    private var danmuHunterNote: String = "AI 规范片名集号 · 并发搜自定弹幕源、弹弹Play 与 B站番剧"
    private var danmuHuntTask: Task<Void, Never>?

    private var isHuntingSubtitle: Bool = false
    private var subtitleHunterNote: String = "公网搜索在线字幕 · 自动解包转码 UTF-8 并可选 AI 双语精译"
    private var subtitleHuntTask: Task<Void, Never>?

    public init(
        store: AppStateStore = .shared,
        onDismissed: (() -> Void)? = nil
    ) {
        self.onDismissed = onDismissed
        super.init(pageTitle: "AI 智能功能中心", store: store)
    }

    deinit {
        danmuHuntTask?.cancel()
        subtitleHuntTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoPrivacyDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateOrPrivacyDidChange),
            name: .marcoStateDidChange,
            object: nil
        )
        if presentingViewController != nil, navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "完成",
                style: .done,
                target: self,
                action: #selector(handleModalDoneTapped)
            )
        }
    }

    @objc private func handleModalDoneTapped() {
        let cb = onDismissed
        dismiss(animated: true) {
            cb?()
        }
    }

    @objc private func handleStateOrPrivacyDidChange() {
        guard isViewLoaded else { return }
        tableView.reloadData()
    }

    override func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default))
        presentAlertSafely(alert)
    }

    private func updateAiToggle(_ on: Bool, mutation: (inout AiConfig) -> Void) {
        guard store.isAiLabUnlocked else {
            tableView.reloadData()
            promptAiLabPasscodeUnlock()
            return
        }
        var next = store.storage.aiConfig()
        mutation(&next)
        store.storage.saveAiConfig(next)
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
    }

    // MARK: - UITableViewDataSource

    public override func numberOfSections(in tableView: UITableView) -> Int { 4 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "总控与智能发现"
        case 1: return "字幕与弹幕增强"
        case 2: return "播放智能诊断"
        case 3: return "AI 实战智能工具"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            guard store.isPrivacySpaceUnlocked else { return nil }
            return "隐私空间安全硬熔断生效中：当前处于隐私空间，所有外部 AI 联网请求与智能检索已被强制拦截。"
        }
        return nil
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 4
        case 1: return 4
        case 2: return 1
        case 3: return 3
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let unlocked = store.isAiLabUnlocked
        let cfg = store.storage.aiConfig()

        switch indexPath.section {
        case 0:
            switch indexPath.row {
            case 0:
                let cell = makeToggleCell(
                    title: "启用 AI 观影能力",
                    subtitle: unlocked ? nil : "需先输入 Ed25519 口令解锁实验室",
                    isOn: unlocked && cfg.enabled
                ) { [weak self] on in
                    self?.updateAiToggle(on) { $0.enabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            case 1:
                let cell = makeToggleCell(title: "AI 自然语言语义找片", isOn: unlocked && cfg.nlSearchEnabled) { [weak self] on in
                    self?.updateAiToggle(on) { $0.nlSearchEnabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            case 2:
                let cell = makeToggleCell(title: "AI 情绪片单策展", isOn: unlocked && cfg.moodCurationEnabled) { [weak self] on in
                    self?.updateAiToggle(on) { $0.moodCurationEnabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            default:
                let cell = makeToggleCell(title: "无剧透观影导览", isOn: unlocked && cfg.spoilerFreeRecapEnabled) { [weak self] on in
                    self?.updateAiToggle(on) { $0.spoilerFreeRecapEnabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            }

        case 1:
            switch indexPath.row {
            case 0:
                let cell = makeToggleCell(title: "智能弹幕剧集匹配", isOn: unlocked && cfg.danmuMatchEnabled) { [weak self] on in
                    self?.updateAiToggle(on) { $0.danmuMatchEnabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            case 1:
                let cell = makeToggleCell(
                    title: "AI 字幕精译（替换 / 残缺覆盖）",
                    subtitle: "已有匹配字幕可替换为 AI 精译版，残缺字幕直接覆盖",
                    isOn: unlocked && cfg.subtitleTranslateEnabled
                ) { [weak self] on in
                    self?.updateAiToggle(on) { $0.subtitleTranslateEnabled = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            case 2:
                let cell = makeValueCell(
                    title: "AI 字幕精译策略",
                    detail: unlocked ? cfg.subtitleRefinementMode.title : "需先解锁",
                    accessory: .disclosureIndicator
                )
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            default:
                let cell = makeToggleCell(
                    title: "残缺字幕自动直接覆盖",
                    isOn: unlocked && cfg.autoOverwriteIncompleteSubtitles
                ) { [weak self] on in
                    self?.updateAiToggle(on) { $0.autoOverwriteIncompleteSubtitles = on }
                }
                if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
                return cell
            }

        case 2:
            let cell = makeToggleCell(title: "AI 播放异常智能诊断", isOn: unlocked && cfg.smartDiagnosticsEnabled) { [weak self] on in
                self?.updateAiToggle(on) { $0.smartDiagnosticsEnabled = on }
            }
            if !unlocked { applyAiLockedRowAppearance(to: cell, isToggleRow: true) }
            return cell

        default:
            switch indexPath.row {
            case 0:
                let cell = makeSubtitleCell(
                    title: isHuntingDanmu ? "AI 智能弹幕猎手（检索中…）" : "AI 智能弹幕猎手",
                    subtitle: unlocked ? danmuHunterNote : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.ai.features.danmu_hunter"
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            case 1:
                let cell = makeSubtitleCell(
                    title: isHuntingSubtitle ? "AI 智能字幕猎手（检索与精译中…）" : "AI 智能字幕猎手",
                    subtitle: unlocked ? subtitleHunterNote : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.ai.features.subtitle_hunter"
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell

            default:
                let cell = makeSubtitleCell(
                    title: "AI 多格式智能造源工坊",
                    subtitle: unlocked
                        ? "上传 .zip/.py/.js/.json/.txt/.m3u/.md · 6 路并发探活合成导入"
                        : "需先输入 Ed25519 口令解锁",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.ai.features.source_workshop"
                if !unlocked { applyAiLockedRowAppearance(to: cell) }
                return cell
            }
        }
    }

    // MARK: - UITableViewDelegate

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        guard store.isAiLabUnlocked else {
            promptAiLabPasscodeUnlock()
            return
        }

        let tappedCell = tableView.cellForRow(at: indexPath)
        switch (indexPath.section, indexPath.row) {
        case (1, 2):
            let current = store.storage.aiConfig().subtitleRefinementMode
            let sheet = UIAlertController(
                title: "AI 字幕精译策略",
                message: "选择已有匹配字幕与残缺字幕的处理策略",
                preferredStyle: .actionSheet
            )
            for mode in AiSubtitleRefinementMode.allCases {
                let mark = mode == current ? " ✓" : ""
                sheet.addAction(UIAlertAction(title: "\(mode.title)\(mark)", style: .default) { [weak self] _ in
                    self?.updateAiToggle(true) { $0.subtitleRefinementMode = mode }
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            anchorActionSheet(sheet, to: tappedCell)
            present(sheet, animated: true)

        case (3, 0):
            promptSmartDanmuHunter()

        case (3, 1):
            promptSmartSubtitleHunter()

        case (3, 2):
            let vc = AiSourceWorkshopViewController(store: store)
            navigationController?.pushViewController(vc, animated: true)

        default:
            break
        }
    }

    // MARK: - AI Live Tools (Smart Danmu Hunter & Smart Subtitle Hunter)

    private func promptSmartDanmuHunter() {
        guard !isHuntingDanmu else {
            showMessage(title: "正在检索弹幕", message: "AI 智能弹幕猎手正在并发检索中，请稍候。")
            return
        }
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 外部请求与弹幕猎手均被拦截。")
            return
        }

        let alert = UIAlertController(
            title: "AI 智能弹幕猎手",
            message: "输入剧名与集数，AI 将规范片名/别名并并发检索自定弹幕源、弹弹Play 与哔哩哔哩番剧弹幕。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "剧名（如：三体 / 葬送的芙莉莲）"
            field.clearButtonMode = .whileEditing
        }
        alert.addTextField { field in
            field.placeholder = "集数（默认 1）"
            field.text = "1"
            field.keyboardType = .numberPad
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "开始搜弹幕", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let rawTitle = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawTitle.isEmpty else {
                self.showMessage(title: "请输入剧名", message: "剧名不能为空。")
                return
            }
            let rawEp = alert?.textFields?.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "1"
            let epIndex = max(1, Int(rawEp) ?? 1)
            self.runSmartDanmuHunter(title: rawTitle, episodeIndex: epIndex)
        })
        presentAlertSafely(alert)
    }

    private func runSmartDanmuHunter(title: String, episodeIndex: Int) {
        danmuHuntTask?.cancel()
        isHuntingDanmu = true
        danmuHunterNote = "正在为《\(title)》第 \(episodeIndex) 集并发搜弹幕…"
        tableView.reloadData()

        let hunter = AiSmartDanmuHunterService(
            aiService: store.aiService,
            danmuService: store.danmuService
        )
        let settings = store.storage.danmuSettings()
        let isPriv = store.isPrivacySpaceUnlocked
        danmuHuntTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isHuntingDanmu = false
                if self.isViewLoaded {
                    self.tableView.reloadData()
                }
            }
            do {
                let result = try await hunter.huntAndMountComments(
                    rawTitle: title,
                    episodeIndex: episodeIndex,
                    settings: settings,
                    includePublicFallback: true,
                    isPrivateSpace: isPriv
                )
                guard !Task.isCancelled else { return }
                self.danmuHunterNote = result.sourceSummary
                MarcoHaptics.success()

                let sourceLabel = result.selectedCandidate?.sourceKind.labelZh ?? "未命中"
                let seasonPart = result.plan.seasonNumber.map { "第 \($0) 季 · " } ?? ""
                let aiTag = result.plan.usedAiNormalization ? "已启用 AI 规范化" : "本地规则规范化"
                self.showMessage(
                    title: "AI 智能弹幕猎手结果",
                    message: "规范剧名：《\(result.plan.canonicalTitle)》（\(seasonPart)第 \(result.plan.episodeIndex) 集 · \(aiTag)）\n命中来源：\(sourceLabel)\n候选总数：\(result.candidates.count) 条\n拉取弹幕：\(result.comments.count) 条\n\n\(result.sourceSummary)"
                )
            } catch is CancellationError {
                return
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.danmuHunterNote = "检索失败：\(msg)"
                MarcoHaptics.error()
                self.showMessage(title: "AI 智能弹幕猎手失败", message: msg)
            }
        }
    }

    private func promptSmartSubtitleHunter() {
        guard !isHuntingSubtitle else {
            showMessage(title: "正在检索字幕", message: "AI 智能字幕猎手正在搜索并精译字幕，请稍候。")
            return
        }
        guard !store.isPrivacySpaceUnlocked else {
            showMessage(title: "隐私空间已熔断", message: "隐私空间解锁期间，所有 AI 外部请求与字幕猎手均被拦截。")
            return
        }

        let alert = UIAlertController(
            title: "AI 智能字幕猎手",
            message: "输入剧名与集数，将并发搜索公网字幕、自动解包转码 UTF-8 并按设置执行 AI 双语精译。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "剧名（如：沙丘 / 权力的游戏）"
            field.clearButtonMode = .whileEditing
        }
        alert.addTextField { field in
            field.placeholder = "集数（电影可留空，剧集填数字）"
            field.keyboardType = .numberPad
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "开始找字幕", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let rawTitle = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawTitle.isEmpty else {
                self.showMessage(title: "请输入剧名", message: "剧名不能为空。")
                return
            }
            let rawEp = alert?.textFields?.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let epIndex: Int? = Int(rawEp).flatMap { $0 > 0 ? $0 : nil }
            self.runSmartSubtitleHunter(title: rawTitle, episodeIndex: epIndex)
        })
        presentAlertSafely(alert)
    }

    private func runSmartSubtitleHunter(title: String, episodeIndex: Int?) {
        subtitleHuntTask?.cancel()
        isHuntingSubtitle = true
        let epText = episodeIndex.map { "第 \($0) 集" } ?? "正片"
        subtitleHunterNote = "正在为《\(title)》（\(epText)）检索并精译字幕…"
        tableView.reloadData()

        let refiner = AiSubtitleRefinementService(aiService: store.aiService)
        let hunter = AiSmartSubtitleHunterService(
            aiService: store.aiService,
            refinementService: refiner
        )
        let cfg = store.storage.aiConfig()
        let isPriv = store.isPrivacySpaceUnlocked
        let assrtToken = store.storage.assrtApiToken(isPrivateSpace: isPriv)
        let openSubtitlesApiKey = store.storage.openSubtitlesApiKey(isPrivateSpace: isPriv)
        subtitleHuntTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isHuntingSubtitle = false
                if self.isViewLoaded {
                    self.tableView.reloadData()
                }
            }
            do {
                let result = try await hunter.huntAndRefineSubtitle(
                    rawTitle: title,
                    episodeIndex: episodeIndex,
                    enableBilingualRefinement: true,
                    displayStyle: cfg.subtitleDisplayStyle,
                    refinementMode: cfg.subtitleRefinementMode == .off ? .overwriteIncomplete : cfg.subtitleRefinementMode,
                    assrtToken: assrtToken,
                    openSubtitlesApiKey: openSubtitlesApiKey,
                    isPrivateSpace: isPriv
                )
                guard !Task.isCancelled else { return }
                self.subtitleHunterNote = result.sourceSummary
                MarcoHaptics.success()

                let provider = result.selectedCandidate?.provider ?? "公网字幕源"
                let matchedName = result.selectedCandidate?.title ?? result.track.title
                let unpackLabel = result.wasArchiveUnpacked ? "已自动解包压缩包" : "直链字幕文件"
                let refineLabel = result.wasAiRefined ? "已完成 AI 双语精译" : "已转码标准 UTF-8"
                self.showMessage(
                    title: "AI 智能字幕猎手结果",
                    message: "匹配字幕：\(matchedName)\n来源平台：\(provider)\n编码转换：\(result.detectedEncoding) → UTF-8（\(unpackLabel)）\n处理状态：\(refineLabel)\n时间轴条目：\(result.cues.count) 条\n\n\(result.sourceSummary)"
                )
            } catch is CancellationError {
                return
            } catch {
                let msg = AiService.redactSecret(error.localizedDescription)
                self.subtitleHunterNote = "检索失败：\(msg)"
                MarcoHaptics.error()
                self.showMessage(title: "AI 智能字幕猎手失败", message: msg)
            }
        }
    }
}

// MARK: - 8. 外观与主题（Grid Density + Card Subtitle Mode + HomeSectionsOrder + TMDB + Cache）

public final class AppearanceSettingsViewController: MarcoBaseSettingsTableController {
    private static let gridDensityLabels: [(id: String, title: String)] = [
        ("compact", "紧凑（高密度海报）"),
        ("standard", "标准（推荐）"),
        ("comfortable", "舒展（大海报视图）"),
    ]

    private static let cardSubtitleLabels: [(id: String, title: String)] = [
        ("remarks", "更新状态 / 集数"),
        ("year_area", "年份与地区"),
        ("site", "所属片源名称"),
        ("none", "隐藏副标题（极简）"),
    ]

    private var cacheSizeText = "计算中…"
    private var tmdbConnectivitySummary = "点击检测"
    private var isTestingTmdbConnectivity = false
    private var tmdbConnectivityTask: Task<Void, Never>?

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "外观与首页定制", store: store)
    }

    deinit {
        tmdbConnectivityTask?.cancel()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        refreshCacheSize()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    private func refreshCacheSize() {
        PosterImageLoader.shared.diskCacheByteCount { [weak self] bytes in
            self?.cacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            self?.tableView.reloadData()
        }
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 4 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "深浅外观模式"
        case 1: return "首页排版与海报网格"
        case 2: return "片方艺术字标与高清剧照"
        case 3: return "图像与规则缓存"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 2:
            return "可选填写个人 TMDB v3 API Key 及自建 API / 图片镜像以加速高清 clearlogo 透明片名与分集剧照加载；留空默认官方直连与内置加密 DoH 加速（3.2 秒探测，连续 3 次失败熔断），绝不内置第三方密钥。"
        default:
            return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 3
        case 1: return 6
        case 2: return 4
        case 3: return 1
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let prefs = store.storage.preferences()

        switch indexPath.section {
        case 0:
            let modes: [(AppThemeMode, String)] = [
                (.system, "跟随系统"),
                (.light, "浅色外观（纯白卡片）"),
                (.dark, "深色影院（曜石黑）"),
            ]
            let entry = modes[indexPath.row]
            return makeValueCell(title: entry.1, accessory: prefs.appThemeMode == entry.0 ? .checkmark : .none)

        case 1:
            switch indexPath.row {
            case 0:
                let hidden = Set(prefs.homeSectionHidden)
                let visibleCount = prefs.effectiveHomeSectionOrder().filter { key in
                    if hidden.contains(key) { return false }
                    if key == "mounted_libraries" && !prefs.isMountedLibrariesVisibleOnHome { return false }
                    return true
                }.count
                return makeValueCell(title: "首页板块开关与顺序", detail: "已显示 \(visibleCount) 项", accessory: .disclosureIndicator)
            case 1:
                let opts = prefs.heroMetadataDisplayOptions
                let ratingsOn = [opts.showDoubanRating, opts.showTmdbRating, opts.showRottenTomatoesRating].filter { $0 }.count
                let metaOn = [opts.showMediaCategory, opts.showCountryArea, opts.showGenres, opts.showYear].filter { $0 }.count
                let cell = makeValueCell(
                    title: "首页推荐铭牌与评分数据源",
                    detail: "评分 \(ratingsOn)/3 · 信息 \(metaOn)/4",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.home.hero_ratings"
                return cell
            case 2:
                let cell = makeToggleCell(
                    title: "首页显示「我的资源库」",
                    subtitle: "关闭后仍可在底部「我的」标签访问已挂载媒体库",
                    isOn: prefs.isMountedLibrariesVisibleOnHome
                ) { [weak self] isOn in
                    guard let self = self else { return }
                    self.store.savePlaybackPreferences { $0.setMountedLibrariesVisibleOnHome(isOn) }
                    if self.tableView.window != nil {
                        self.tableView.reloadRows(at: [IndexPath(row: 0, section: 1)], with: .none)
                    } else {
                        self.tableView.reloadData()
                    }
                }
                cell.accessibilityIdentifier = "marco.settings.home.show_mounted_libraries"
                return cell
            case 3:
                let label = Self.gridDensityLabels.first(where: { $0.id == prefs.gridDensity })?.title ?? "标准（推荐）"
                return makeValueCell(title: "海报网格密度", detail: label, accessory: .disclosureIndicator)
            case 4:
                let label = Self.cardSubtitleLabels.first(where: { $0.id == prefs.cardSubtitleMode })?.title ?? "更新状态 / 集数"
                return makeValueCell(title: "卡片副标题模式", detail: label, accessory: .disclosureIndicator)
            default:
                let cell = makeValueCell(
                    title: "底部导航栏样式",
                    detail: prefs.iosBottomDockStyle.displayTitle,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.appearance.bottom_dock_style"
                return cell
            }

        case 2:
            switch indexPath.row {
            case 0:
                let configured = store.storage.hasTmdbApiKey
                let cell = makeValueCell(
                    title: "个人 TMDB API Key（可选）",
                    detail: configured ? "已配置" : "未填写（免 Key 模式）",
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.textColor = configured ? MarcoColors.success : MarcoColors.secondaryText
                return cell

            case 1:
                let apiMirror = store.storage.tmdbApiMirror()
                let cell = makeValueCell(
                    title: "TMDB API 镜像（可选）",
                    detail: apiMirror.isEmpty ? "官方直连（3.2s / 连续 3 次失败熔断）" : apiMirror,
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                cell.detailTextLabel?.textColor = apiMirror.isEmpty ? MarcoColors.secondaryText : MarcoColors.success
                return cell

            case 2:
                let imageMirror = store.storage.tmdbImageMirror()
                let cell = makeValueCell(
                    title: "TMDB 图片镜像（可选）",
                    detail: imageMirror.isEmpty ? "官方直连（w1280/w500）" : imageMirror,
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                cell.detailTextLabel?.textColor = imageMirror.isEmpty ? MarcoColors.secondaryText : MarcoColors.success
                return cell

            default:
                let cell = makeValueCell(
                    title: "测试 TMDB 连通性（API / 反代 / 图床）",
                    detail: isTestingTmdbConnectivity ? "检测中…" : tmdbConnectivitySummary,
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.tmdb.test_connectivity"
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                if tmdbConnectivitySummary.contains("✕") {
                    cell.detailTextLabel?.textColor = MarcoColors.destructive
                } else if tmdbConnectivitySummary.contains("✓") {
                    cell.detailTextLabel?.textColor = MarcoColors.success
                } else {
                    cell.detailTextLabel?.textColor = MarcoColors.secondaryText
                }
                return cell
            }

        default:
            return makeValueCell(title: "清理海报与广告拦截缓存", detail: cacheSizeText, accessory: .disclosureIndicator)
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)

        switch (indexPath.section, indexPath.row) {
        case (0, _):
            let modes: [AppThemeMode] = [.system, .light, .dark]
            store.applyThemeMode(modes[indexPath.row], animated: true)
            tableView.reloadData()

        case (1, 0):
            let orderVC = HomeSectionsOrderViewController(store: store)
            navigationController?.pushViewController(orderVC, animated: true)

        case (1, 1):
            let heroRatingsVC = HeroRatingsSettingsViewController(store: store)
            navigationController?.pushViewController(heroRatingsVC, animated: true)

        case (1, 2):
            break

        case (1, 3):
            let sheet = UIAlertController(title: "选择海报网格密度", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for item in Self.gridDensityLabels {
                sheet.addAction(UIAlertAction(title: item.title, style: .default) { [weak self] _ in
                    guard let self = self else { return }
                    self.store.storage.updatePreferences { $0.gridDensity = item.id }
                    NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                    self.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (1, 4):
            let sheet = UIAlertController(title: "选择卡片副标题模式", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for item in Self.cardSubtitleLabels {
                sheet.addAction(UIAlertAction(title: item.title, style: .default) { [weak self] _ in
                    guard let self = self else { return }
                    self.store.storage.updatePreferences { $0.cardSubtitleMode = item.id }
                    NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                    self.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (1, 5):
            let sheet = UIAlertController(
                title: "选择底部导航栏样式",
                message: "仅作用于 iPhone 及紧凑竖屏底部栏，切换后即时生效。",
                preferredStyle: .actionSheet
            )
            anchorActionSheet(sheet, to: tappedCell)
            for style in IosBottomDockStyle.allCases {
                sheet.addAction(UIAlertAction(title: style.displayTitle, style: .default) { [weak self] _ in
                    guard let self = self else { return }
                    self.store.storage.updatePreferences { $0.iosBottomDockStyle = style }
                    NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                    self.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case (2, 0):
            promptTmdbApiKey()

        case (2, 1):
            promptTmdbApiMirror()

        case (2, 2):
            promptTmdbImageMirror()

        case (2, 3):
            runTmdbConnectivityTest()

        case (3, 0):
            DohResolver.shared.clearCache()
            TmdbNetworkCoordinator.shared.resetCircuitBreakers()
            StylizedTitleLogoService.shared.clearAllCaches()
            CinemaDepthTitleView.clearAllDecodedLogoCaches()
            PosterImageLoader.shared.clearAllCaches { [weak self] in
                HeadlessMediaWebSniffer.clearAdBlockCache {
                    self?.refreshCacheSize()
                    self?.showMessage(title: "已清理", message: "海报磁盘缓存、艺术字标缓存与广告拦截规则缓存已清空。")
                }
            }

        default:
            break
        }
    }

    private func validatedMirrorBaseUrl(_ raw: String, kind: TmdbHostKind) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ""
        }
        guard !trimmed.contains(where: { $0.isWhitespace }) else {
            return nil
        }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let comps = URLComponents(string: candidate),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = comps.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty,
              (host.contains(".") || host.contains(":") || host.lowercased() == "localhost")
        else {
            return nil
        }
        switch kind {
        case .api:
            return TmdbNetworkCoordinator.normalizeApiMirrorBaseUrl(candidate)
        case .image:
            return TmdbNetworkCoordinator.normalizeImageMirrorBaseUrl(candidate)
        }
    }

    private func runTmdbConnectivityTest() {
        guard !isTestingTmdbConnectivity else { return }
        isTestingTmdbConnectivity = true
        tmdbConnectivitySummary = "检测中…"
        tableView.reloadSections(IndexSet(integer: 2), with: .none)

        let apiKey = store.storage.tmdbApiKey()
        let storage = store.storage
        tmdbConnectivityTask?.cancel()
        tmdbConnectivityTask = Task { [weak self] in
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 6
            cfg.timeoutIntervalForResource = 12
            let probeSession = URLSession(configuration: cfg)
            defer { probeSession.finishTasksAndInvalidate() }

            let report = await TmdbNetworkCoordinator.shared.testConnectivity(
                apiKey: apiKey,
                session: probeSession,
                storage: storage
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.isTestingTmdbConnectivity = false
                self.tmdbConnectivitySummary = report.summaryText
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
                let title = (report.apiOk && report.imageOk)
                    ? "TMDB 连通正常"
                    : "TMDB 连通性诊断"
                let detail = """
                API 通道：\(report.apiMessage)（\(report.apiRoute)，\(report.apiLatencyMs)ms）
                图床通道：\(report.imageMessage)（\(report.imageRoute)，\(report.imageLatencyMs)ms）
                """
                self.showMessage(title: title, message: detail)
            }
        }
    }

    private func promptTmdbApiKey() {
        let hasKey = store.storage.hasTmdbApiKey
        let alert = UIAlertController(
            title: "个人 TMDB API Key（可选）",
            message: "可选填写个人 TMDB v3 API Key 以优先拉取高清官方 clearlogo 透明片名与分集剧照；密钥仅加密存储于系统 Keychain，留空也可免 Key 自动匹配。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = hasKey ? "已配置（重新输入以覆盖）" : "输入 TMDB v3 API Key"
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if hasKey {
            alert.addAction(UIAlertAction(title: "清除", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.saveTmdbApiKey("")
                self.tmdbConnectivitySummary = "点击检测"
                DohResolver.shared.clearCache()
                TmdbNetworkCoordinator.shared.resetCircuitBreakers()
                StylizedTitleLogoService.shared.clearAllCaches()
                CinemaDepthTitleView.clearAllDecodedLogoCaches()
                PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.store.storage.saveTmdbApiKey(raw)
            self.tmdbConnectivitySummary = "点击检测"
            DohResolver.shared.clearCache()
            TmdbNetworkCoordinator.shared.resetCircuitBreakers()
            StylizedTitleLogoService.shared.clearAllCaches()
            CinemaDepthTitleView.clearAllDecodedLogoCaches()
            PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
        })
        present(alert, animated: true)
    }

    private func promptTmdbApiMirror() {
        let current = store.storage.tmdbApiMirror()
        let alert = UIAlertController(
            title: "TMDB API 镜像（可选）",
            message: "填写您自建的 TMDB API 反向代理域名或根地址（自动补全 https:// 并剔除多余 /3 后缀；留空恢复官方直连与 3.2s 探测、连续 3 次失败自动熔断）。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "https://tmdb-api.example"
            field.text = current
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if !current.isEmpty {
            alert.addAction(UIAlertAction(title: "恢复官方直连", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.setTmdbMirrors(
                    apiMirror: "",
                    imageMirror: self.store.storage.tmdbImageMirror()
                )
                self.tmdbConnectivitySummary = "点击检测"
                DohResolver.shared.clearCache()
                TmdbNetworkCoordinator.shared.resetCircuitBreakers()
                StylizedTitleLogoService.shared.clearAllCaches()
                CinemaDepthTitleView.clearAllDecodedLogoCaches()
                PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text ?? ""
            guard let normalized = self.validatedMirrorBaseUrl(raw, kind: .api) else {
                self.showMessage(
                    title: "镜像地址格式无效",
                    message: "请输入有效的反代域名或 http(s):// 地址，或留空恢复官方直连。"
                )
                return
            }
            self.store.storage.setTmdbMirrors(
                apiMirror: normalized,
                imageMirror: self.store.storage.tmdbImageMirror()
            )
            self.tmdbConnectivitySummary = "点击检测"
            DohResolver.shared.clearCache()
            TmdbNetworkCoordinator.shared.resetCircuitBreakers()
            StylizedTitleLogoService.shared.clearAllCaches()
            CinemaDepthTitleView.clearAllDecodedLogoCaches()
            PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
        })
        present(alert, animated: true)
    }

    private func promptTmdbImageMirror() {
        let current = store.storage.tmdbImageMirror()
        let alert = UIAlertController(
            title: "TMDB 图片镜像（可选）",
            message: "填写您自建的 TMDB 图片反向代理域名或根地址（自动补全 https:// 并剔除多余 /t/p 后缀；留空恢复官方直连 w1280/w500）。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "https://tmdb-img.example"
            field.text = current
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if !current.isEmpty {
            alert.addAction(UIAlertAction(title: "恢复官方直连", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.setTmdbMirrors(
                    apiMirror: self.store.storage.tmdbApiMirror(),
                    imageMirror: ""
                )
                self.tmdbConnectivitySummary = "点击检测"
                DohResolver.shared.clearCache()
                TmdbNetworkCoordinator.shared.resetCircuitBreakers()
                StylizedTitleLogoService.shared.clearAllCaches()
                CinemaDepthTitleView.clearAllDecodedLogoCaches()
                PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
                PosterImageLoader.shared.clearAllCaches { [weak self] in
                    self?.refreshCacheSize()
                }
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text ?? ""
            guard let normalized = self.validatedMirrorBaseUrl(raw, kind: .image) else {
                self.showMessage(
                    title: "镜像地址格式无效",
                    message: "请输入有效的反代域名或 http(s):// 地址，或留空恢复官方直连。"
                )
                return
            }
            self.store.storage.setTmdbMirrors(
                apiMirror: self.store.storage.tmdbApiMirror(),
                imageMirror: normalized
            )
            self.tmdbConnectivitySummary = "点击检测"
            DohResolver.shared.clearCache()
            TmdbNetworkCoordinator.shared.resetCircuitBreakers()
            StylizedTitleLogoService.shared.clearAllCaches()
            CinemaDepthTitleView.clearAllDecodedLogoCaches()
            PosterImageLoader.shared.clearTransientFailureCachesForRefresh()
            PosterImageLoader.shared.clearAllCaches { [weak self] in
                self?.refreshCacheSize()
            }
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
        })
        present(alert, animated: true)
    }
}

// MARK: - 8B. 首页推荐铭牌与评分数据源（豆瓣 / TMDB / 烂番茄开关 + 剧集元数据开关 + 免费配置通道与指引）

public final class HeroRatingsSettingsViewController: MarcoBaseSettingsTableController {
    private var tmdbConnectivitySummary = "点击检测"
    private var isTestingTmdbConnectivity = false
    private var tmdbConnectivityTask: Task<Void, Never>?

    private var mdblistConnectivitySummary = "点击检测"
    private var isTestingMdblistConnectivity = false
    private var mdblistConnectivityTask: Task<Void, Never>?

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "首页铭牌与评分数据源", store: store)
    }

    deinit {
        tmdbConnectivityTask?.cancel()
        mdblistConnectivityTask?.cancel()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "首页评分铭牌显示（专属小图标 + 指数）"
        case 1: return "首页剧集信息展示"
        case 2: return "评分数据源配置通道与获取指引"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "首页沉浸式推荐海报以无边框专属铭牌图标直接呈现评分指数；关闭任意开关后立即隐藏对应铭牌，且不再发起多余联网查询。"
        case 1:
            return "可按个人偏好自由开关剧集类别、国家地区、剧集类型与上映年份。"
        case 2:
            return "豆瓣免登录开箱即用；TMDB 与烂番茄均内置免 Key 兜底，如遇网络受限或希望获得 100% 稳定官方指数，可在上方填写个人免费 Key（仅加密保存于 Apple Keychain，绝不上传第三方）。"
        default:
            return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 3
        case 1: return 4
        case 2: return 7
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let prefs = store.storage.preferences()

        switch indexPath.section {
        case 0:
            switch indexPath.row {
            case 0:
                let cell = makeToggleCell(
                    title: "豆瓣评分铭牌",
                    subtitle: "免登录免 Key · 自动直连豆瓣公开元数据",
                    isOn: prefs.heroShowDoubanRating
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowDoubanRating = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.douban"
                return cell

            case 1:
                let subtitle = store.storage.hasTmdbApiKey
                    ? "已配置个人 TMDB API Key（官方高速直连）"
                    : "已启用免 Key 网页兜底；下方可填写免费 API Key 提升命中率"
                let cell = makeToggleCell(
                    title: "TMDB 评分铭牌",
                    subtitle: subtitle,
                    isOn: prefs.heroShowTmdbRating
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowTmdbRating = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.tmdb"
                return cell

            default:
                let subtitle = store.storage.hasMdblistApiKey
                    ? "已配置 MDBList 免费 Key（官方 Tomatometer 稳定直连）"
                    : "默认免 Key 联网匹配；建议在下方填写免费 MDBList Key 提升稳定度"
                let cell = makeToggleCell(
                    title: "烂番茄新鲜度铭牌",
                    subtitle: subtitle,
                    isOn: prefs.heroShowRottenTomatoesRating
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowRottenTomatoesRating = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.rt"
                return cell
            }

        case 1:
            switch indexPath.row {
            case 0:
                let cell = makeToggleCell(
                    title: "剧集类别",
                    subtitle: "电影 / 剧集 / 动漫 / 综艺 / 纪录片 / 短剧",
                    isOn: prefs.heroShowMediaCategory
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowMediaCategory = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.category"
                return cell

            case 1:
                let cell = makeToggleCell(
                    title: "国家地区",
                    subtitle: "如：中国大陆 / 美国 / 日本 / 韩国 / 英国",
                    isOn: prefs.heroShowCountryArea
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowCountryArea = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.area"
                return cell

            case 2:
                let cell = makeToggleCell(
                    title: "剧集类型",
                    subtitle: "如：科幻 · 悬疑 · 动作 · 喜剧",
                    isOn: prefs.heroShowGenres
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowGenres = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.genres"
                return cell

            default:
                let cell = makeToggleCell(
                    title: "上映年份",
                    subtitle: "如：2026",
                    isOn: prefs.heroShowYear
                ) { [weak self] isOn in
                    self?.store.savePlaybackPreferences { $0.heroShowYear = isOn }
                }
                cell.accessibilityIdentifier = "marco.settings.hero.toggle.year"
                return cell
            }

        default:
            switch indexPath.row {
            case 0:
                let cell = makeValueCell(
                    title: "豆瓣评分通道",
                    detail: "免登录 / 免 Key 已就绪",
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.textColor = MarcoColors.success
                cell.accessibilityIdentifier = "marco.settings.hero.douban_status"
                return cell

            case 1:
                let configured = store.storage.hasTmdbApiKey
                let cell = makeValueCell(
                    title: "TMDB API Key（官方免费）",
                    detail: configured ? "已配置" : "未填写（免 Key 兜底）",
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.textColor = configured ? MarcoColors.success : MarcoColors.secondaryText
                cell.accessibilityIdentifier = "marco.settings.hero.tmdb_key"
                return cell

            case 2:
                let apiMirror = store.storage.tmdbApiMirror()
                let cell = makeValueCell(
                    title: "TMDB API 反代镜像（可选）",
                    detail: apiMirror.isEmpty ? "官方直连" : apiMirror,
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                cell.detailTextLabel?.textColor = apiMirror.isEmpty ? MarcoColors.secondaryText : MarcoColors.success
                cell.accessibilityIdentifier = "marco.settings.hero.tmdb_mirror"
                return cell

            case 3:
                let cell = makeValueCell(
                    title: "测试 TMDB 数据源连通性",
                    detail: isTestingTmdbConnectivity ? "检测中…" : tmdbConnectivitySummary,
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                if tmdbConnectivitySummary.contains("✕") {
                    cell.detailTextLabel?.textColor = MarcoColors.destructive
                } else if tmdbConnectivitySummary.contains("✓") {
                    cell.detailTextLabel?.textColor = MarcoColors.success
                } else {
                    cell.detailTextLabel?.textColor = MarcoColors.secondaryText
                }
                cell.accessibilityIdentifier = "marco.settings.hero.tmdb_test"
                return cell

            case 4:
                let configured = store.storage.hasMdblistApiKey
                let cell = makeValueCell(
                    title: "烂番茄 · MDBList Key（官方免费）",
                    detail: configured ? "已配置" : "未填写（免 Key 兜底）",
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.textColor = configured ? MarcoColors.success : MarcoColors.secondaryText
                cell.accessibilityIdentifier = "marco.settings.hero.mdblist_key"
                return cell

            case 5:
                let cell = makeValueCell(
                    title: "测试烂番茄（MDBList）接口连通性",
                    detail: isTestingMdblistConnectivity ? "检测中…" : mdblistConnectivitySummary,
                    accessory: .disclosureIndicator
                )
                cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
                if mdblistConnectivitySummary.contains("✕") {
                    cell.detailTextLabel?.textColor = MarcoColors.destructive
                } else if mdblistConnectivitySummary.contains("✓") {
                    cell.detailTextLabel?.textColor = MarcoColors.success
                } else {
                    cell.detailTextLabel?.textColor = MarcoColors.secondaryText
                }
                cell.accessibilityIdentifier = "marco.settings.hero.mdblist_test"
                return cell

            default:
                let cell = makeValueCell(
                    title: "免费 API Key 获取与网络指引",
                    detail: "查看步骤",
                    accessory: .disclosureIndicator
                )
                cell.accessibilityIdentifier = "marco.settings.hero.datasource_guide"
                return cell
            }
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 2 else { return }

        switch indexPath.row {
        case 0:
            showMessage(
                title: "豆瓣评分（免登录免 Key）",
                message: "豆瓣评分通道已内置公开元数据直连，无需登录豆瓣账号也无需填写 API Key，会自动识别译名别名并补全豆瓣评分、国家地区、剧集类别与剧集类型。"
            )
        case 1:
            promptTmdbApiKey()
        case 2:
            promptTmdbApiMirror()
        case 3:
            runTmdbConnectivityTest()
        case 4:
            promptMdblistApiKey()
        case 5:
            runMdblistConnectivityTest()
        default:
            showDataSourceGuide()
        }
    }

    private func showDataSourceGuide() {
        let guide = """
        1. 豆瓣评分：完全免登录、免 API Key，开箱即用。

        2. TMDB 评分与类型：
        • 默认已内置免 Key 网页兜底与加密 DoH 解析。
        • 若需更高命中率、更完整的中文字段与高清透明片名，可在浏览器访问 themoviedb.org 注册免费账号，依次进入「设置 → API → 创建 Developer Key」，复制 v3 API Key 填入本页。
        • 如当前网络直连 TMDB 受限，可在「TMDB API 反代镜像」填入个人反代域名。

        3. 烂番茄（Rotten Tomatoes）新鲜度：
        • 烂番茄官方未向个人用户开放免费公开 API；应用默认内置免 Key 联网匹配兜底。
        • 若需 100% 稳定获取官方 Tomatometer 专业新鲜度指数，推荐前往 mdblist.com 登录免费账号，进入「Preferences → API Key」新建免费密钥（每日 1000 次免费额度），复制粘贴至本页「烂番茄 · MDBList Key」并点击测通即可。
        """
        showMessage(title: "三大评分数据源配置指引", message: guide)
    }

    private func promptTmdbApiKey() {
        let hasKey = store.storage.hasTmdbApiKey
        let alert = UIAlertController(
            title: "TMDB API Key（官方免费）",
            message: "获取步骤：前往 themoviedb.org 注册免费账号 → 设置 → API → 申请 Developer Key 并复制 v3 API Key。留空将使用内置免 Key 兜底模式，密钥仅加密存储于本机 Keychain。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = hasKey ? "已配置（重新输入以覆盖）" : "粘贴 TMDB v3 API Key"
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if hasKey {
            alert.addAction(UIAlertAction(title: "清除", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.saveTmdbApiKey("")
                self.tmdbConnectivitySummary = "点击检测"
                DohResolver.shared.clearCache()
                TmdbNetworkCoordinator.shared.resetCircuitBreakers()
                TmdbNetworkCoordinator.clearTmdbFastMetadataCache()
                StylizedTitleLogoService.shared.clearAllCaches()
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadData()
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.store.storage.saveTmdbApiKey(raw)
            self.tmdbConnectivitySummary = "点击检测"
            DohResolver.shared.clearCache()
            TmdbNetworkCoordinator.shared.resetCircuitBreakers()
            TmdbNetworkCoordinator.clearTmdbFastMetadataCache()
            StylizedTitleLogoService.shared.clearAllCaches()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadData()
        })
        present(alert, animated: true)
    }

    private func promptTmdbApiMirror() {
        let current = store.storage.tmdbApiMirror()
        let alert = UIAlertController(
            title: "TMDB API 反代镜像（可选）",
            message: "当所在网络无法直连 TMDB 时，可填写自建 TMDB API 反代域名（自动补全 https:// 并剔除多余 /3）；留空恢复官方直连。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "https://tmdb-api.example"
            field.text = current
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if !current.isEmpty {
            alert.addAction(UIAlertAction(title: "恢复官方直连", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.setTmdbMirrors(
                    apiMirror: "",
                    imageMirror: self.store.storage.tmdbImageMirror()
                )
                self.tmdbConnectivitySummary = "点击检测"
                TmdbNetworkCoordinator.clearTmdbFastMetadataCache()
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadData()
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if raw.isEmpty {
                self.store.storage.setTmdbMirrors(
                    apiMirror: "",
                    imageMirror: self.store.storage.tmdbImageMirror()
                )
            } else {
                let candidate = raw.contains("://") ? raw : "https://\(raw)"
                guard let comps = URLComponents(string: candidate),
                      let scheme = comps.scheme?.lowercased(),
                      (scheme == "http" || scheme == "https"),
                      let host = comps.host?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !host.isEmpty,
                      (host.contains(".") || host.contains(":") || host.lowercased() == "localhost")
                else {
                    self.showMessage(title: "镜像地址格式无效", message: "请输入有效的反代域名或 http(s):// 地址，或留空恢复官方直连。")
                    return
                }
                let normalized = TmdbNetworkCoordinator.normalizeApiMirrorBaseUrl(candidate)
                self.store.storage.setTmdbMirrors(
                    apiMirror: normalized,
                    imageMirror: self.store.storage.tmdbImageMirror()
                )
            }
            self.tmdbConnectivitySummary = "点击检测"
            TmdbNetworkCoordinator.clearTmdbFastMetadataCache()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadData()
        })
        present(alert, animated: true)
    }

    private func runTmdbConnectivityTest() {
        guard !isTestingTmdbConnectivity else { return }
        isTestingTmdbConnectivity = true
        tmdbConnectivitySummary = "检测中…"
        tableView.reloadSections(IndexSet(integer: 2), with: .none)

        let apiKey = store.storage.tmdbApiKey()
        let storage = store.storage
        tmdbConnectivityTask?.cancel()
        tmdbConnectivityTask = Task { [weak self] in
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 6
            cfg.timeoutIntervalForResource = 12
            let probeSession = URLSession(configuration: cfg)
            defer { probeSession.finishTasksAndInvalidate() }

            let report = await TmdbNetworkCoordinator.shared.testConnectivity(
                apiKey: apiKey,
                session: probeSession,
                storage: storage
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.isTestingTmdbConnectivity = false
                self.tmdbConnectivitySummary = report.summaryText
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
                let title = (report.apiOk && report.imageOk) ? "TMDB 数据源连通正常" : "TMDB 连通性诊断"
                let detail = """
                API 通道：\(report.apiMessage)（\(report.apiRoute)，\(report.apiLatencyMs)ms）
                图床通道：\(report.imageMessage)（\(report.imageRoute)，\(report.imageLatencyMs)ms）
                """
                self.showMessage(title: title, message: detail)
            }
        }
    }

    private func promptMdblistApiKey() {
        let hasKey = store.storage.hasMdblistApiKey
        let alert = UIAlertController(
            title: "烂番茄 · MDBList Key（官方免费）",
            message: "烂番茄官方无免费直连接口。推荐前往 mdblist.com 注册/登录免费账号 → Preferences → API Key 新建密钥（每日 1000 次免费额度），粘贴后即可稳定获取官方烂番茄新鲜度指数。密钥仅存于本机 Keychain。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = hasKey ? "已配置（重新输入以覆盖）" : "粘贴 MDBList API Key"
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if hasKey {
            alert.addAction(UIAlertAction(title: "清除", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                self.store.storage.saveMdblistApiKey("")
                self.mdblistConnectivitySummary = "点击检测"
                StylizedTitleLogoService.clearMdblistCache()
                NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
                self.tableView.reloadData()
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.store.storage.saveMdblistApiKey(raw)
            self.mdblistConnectivitySummary = "点击检测"
            StylizedTitleLogoService.clearMdblistCache()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.tableView.reloadData()
        })
        present(alert, animated: true)
    }

    private func runMdblistConnectivityTest() {
        guard !isTestingMdblistConnectivity else { return }
        let key = store.storage.mdblistApiKey()
        guard !key.isEmpty else {
            showMessage(
                title: "尚未填写 MDBList Key",
                message: "请先点击上方「烂番茄 · MDBList Key（官方免费）」填入从 mdblist.com 申请的免费 Key，再点击连通性检测。留空时首页仍会使用内置免 Key 联网匹配兜底。"
            )
            return
        }
        isTestingMdblistConnectivity = true
        mdblistConnectivitySummary = "检测中…"
        tableView.reloadSections(IndexSet(integer: 2), with: .none)

        mdblistConnectivityTask?.cancel()
        mdblistConnectivityTask = Task { [weak self] in
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 8
            cfg.timeoutIntervalForResource = 12
            let probeSession = URLSession(configuration: cfg)
            defer { probeSession.finishTasksAndInvalidate() }

            let result = await StylizedTitleLogoService.testMdblistConnectivity(
                apiKey: key,
                session: probeSession
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.isTestingMdblistConnectivity = false
                self.mdblistConnectivitySummary = result.ok ? "✓ 接口可用" : "✕ 检测失败"
                self.tableView.reloadSections(IndexSet(integer: 2), with: .none)
                self.showMessage(
                    title: result.ok ? "烂番茄（MDBList）连通正常" : "烂番茄（MDBList）检测失败",
                    message: result.message
                )
            }
        }
    }
}

// MARK: - 9. 隐私空间（Auto-Lock Timeout + PIN Length + Biometrics + Lock/Unlock）

public final class PrivacySpaceSettingsViewController: MarcoBaseSettingsTableController {
    private static let autoLockSecondsKey = "marco_ios_privacy_autolock_sec"
    private static let pinLengthKey = "marco_ios_privacy_pin_length"

    private static let autoLockOptions: [(seconds: Int, label: String)] = [
        (0, "切入后台立即锁定"),
        (60, "1 分钟后自动锁定"),
        (300, "5 分钟后自动锁定"),
        (900, "15 分钟后自动锁定"),
        (-1, "仅手动锁定"),
    ]

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "隐私空间", store: store)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleSpaceOrStateChanged), name: .marcoPrivacyDidChange, object: nil)
        nc.addObserver(self, selector: #selector(handleSpaceOrStateChanged), name: .marcoStateDidChange, object: nil)
    }

    @objc private func handleSpaceOrStateChanged() {
        tableView.reloadData()
    }

    private var selectedAutoLockSeconds: Int {
        get {
            if store.storage.defaults.object(forKey: Self.autoLockSecondsKey) == nil { return 0 }
            return store.storage.defaults.integer(forKey: Self.autoLockSecondsKey)
        }
        set {
            store.storage.defaults.set(newValue, forKey: Self.autoLockSecondsKey)
        }
    }

    private var preferredPinLength: Int {
        get {
            let stored = store.storage.defaults.integer(forKey: Self.pinLengthKey)
            if stored == 6 { return 6 }
            if stored == 4 { return 4 }
            if store.storage.hasPrivacyPin() {
                return store.storage.privacyPinExpectedLength() >= 6 ? 6 : 4
            }
            return 4
        }
        set {
            store.storage.defaults.set(newValue, forKey: Self.pinLengthKey)
        }
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "独立空间配置同步"
        default: return "身份锁、自动锁定与生物识别"
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "隐私空间拥有独立的外观主题、首页板块、播放解码、弹幕、网盘授权与片源列表；一键读取外部设置后，隐私空间内的后续修改仍完全独立，绝不影响外部空间。"
        default:
            return "五连击品牌 Logo 隐蔽切换：在首页左上角连续点击 5 次 Marco Movie 标志（1.8 秒内）即可唤起隐私空间验证；锁定后立即清空内存海报缓存并自动与 WebDAV 云端隔离。"
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        default: return 5
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = makeSubtitleCell(
                title: "一键读取外部空间设置",
                subtitle: "读取外部外观、首页板块、播放、弹幕、网盘授权与 TMDB，或克隆片源副本",
                accessory: .disclosureIndicator
            )
            cell.accessibilityIdentifier = "marco.privacy.import_outer_settings_button"
            cell.textLabel?.font = MarcoTypography.bodySemibold
            cell.textLabel?.textColor = MarcoColors.ratingGold
            cell.imageView?.image = MarcoSymbols.image(
                "square.and.arrow.down",
                pointSize: 18,
                weight: .semibold,
                hierarchicalColor: MarcoColors.ratingGold
            )
            cell.imageView?.tintColor = MarcoColors.ratingGold
            return cell
        }

        switch indexPath.row {
        case 0:
            let title = store.isPrivacySpaceUnlocked ? "立即锁定隐私空间" : "解锁进入隐私空间"
            let detail = store.isPrivacySpaceUnlocked ? "当前已解锁" : "当前已锁定"
            let cell = makeValueCell(title: title, detail: detail, accessory: .disclosureIndicator)
            cell.detailTextLabel?.textColor = store.isPrivacySpaceUnlocked ? MarcoColors.ratingGold : MarcoColors.secondaryText
            return cell
        case 1:
            let autoLabel = Self.autoLockOptions.first(where: { $0.seconds == selectedAutoLockSeconds })?.label ?? "切入后台立即锁定"
            return makeValueCell(title: "自动锁定超时", detail: autoLabel, accessory: .disclosureIndicator)
        case 2:
            return makeValueCell(title: "PIN 密码位数", detail: "\(preferredPinLength) 位数字", accessory: .disclosureIndicator)
        case 3:
            let hasPin = store.storage.hasPrivacyPin()
            return makeValueCell(
                title: hasPin ? "修改 PBKDF2 PIN 密码" : "设置 PBKDF2 PIN 密码",
                detail: hasPin ? "已设置" : "未设置",
                accessory: .disclosureIndicator
            )
        default:
            let bio = BiometricPrivacyAuth.availableBiometry()
            return makeToggleCell(
                title: "使用 \(bio.displayName) 快速解锁",
                subtitle: bio == .none ? "当前设备未启用生物识别" : "验证 PIN 时自动触发 \(bio.displayName)",
                isOn: store.isBiometricUnlockEnabled && bio != .none
            ) { [weak self] on in
                self?.store.isBiometricUnlockEnabled = on
            }
        }
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)

        if indexPath.section == 0 {
            MarcoHaptics.selection()
            store.presentImportOuterSettingsSheet(from: self, sourceView: tappedCell) { [weak self] _ in
                self?.tableView.reloadData()
            }
            return
        }

        guard indexPath.section == 1 else { return }

        switch indexPath.row {
        case 0:
            if store.isPrivacySpaceUnlocked {
                store.lockPrivacySpace()
                tableView.reloadData()
            } else {
                store.promptUnlockPrivacySpace(from: self) { [weak self] _ in
                    self?.tableView.reloadData()
                }
            }

        case 1:
            let sheet = UIAlertController(title: "隐私空间自动锁定超时", message: nil, preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for opt in Self.autoLockOptions {
                sheet.addAction(UIAlertAction(title: opt.label, style: .default) { [weak self] _ in
                    self?.selectedAutoLockSeconds = opt.seconds
                    self?.tableView.reloadData()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case 2:
            let sheet = UIAlertController(title: "选择 PIN 密码长度", message: "更换位数后将引导重新设置 PBKDF2 PIN 密码。", preferredStyle: .actionSheet)
            anchorActionSheet(sheet, to: tappedCell)
            for len in [4, 6] {
                sheet.addAction(UIAlertAction(title: "\(len) 位数字 PIN", style: .default) { [weak self] _ in
                    guard let self = self else { return }
                    self.preferredPinLength = len
                    self.tableView.reloadData()
                    if self.store.storage.hasPrivacyPin() {
                        self.presentPinSetup(length: len)
                    }
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(sheet, animated: true)

        case 3:
            presentPinSetup(length: preferredPinLength)

        default:
            break
        }
    }

    private func presentPinSetup(length: Int) {
        PrivacyPinViewController.present(
            from: self,
            mode: .setup,
            pinLength: length,
            allowsBiometrics: false,
            autoPromptBiometrics: false
        ) { [weak self] result in
            guard let self = self else { return }
            if case .created(let pin) = result {
                try? self.store.storage.setPrivacyPin(pin)
                self.tableView.reloadData()
                self.showMessage(title: "PIN 已更新", message: "\(length) 位隐私密码已采用 PBKDF2-SHA256 加密存入 Keychain。")
            }
        }
    }
}

// MARK: - 10. 检查更新与关于（原生 iOS「软件更新」设置样式 + 一键巨魔 / 轻松签导入 + 一键导出备份）

private final class SoftwareUpdateSummaryCell: UITableViewCell {
    static let reuseIdentifier = "SoftwareUpdateSummaryCell"

    enum StatusTone {
        case normal
        case success
        case error
    }

    // Calibrated opaque light/dark surface and ink pairs (> 9:1 WCAG AAA contrast in both modes).
    private static let metaTextColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.239, green: 0.259, blue: 0.310, alpha: 1.0),
        dark: UIColor(red: 0.780, green: 0.812, blue: 0.878, alpha: 1.0)
    )
    private static let notesSurfaceColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.945, green: 0.953, blue: 0.973, alpha: 1.0),
        dark: UIColor(red: 0.118, green: 0.133, blue: 0.176, alpha: 1.0)
    )
    private static let notesBodyTextColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.141, green: 0.157, blue: 0.200, alpha: 1.0),
        dark: UIColor(red: 0.890, green: 0.910, blue: 0.957, alpha: 1.0)
    )
    private static let channelPillTextColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.000, green: 0.349, blue: 0.722, alpha: 1.0),
        dark: UIColor(red: 0.471, green: 0.722, blue: 1.000, alpha: 1.0)
    )
    private static let channelPillSurfaceColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.000, green: 0.443, blue: 0.890, alpha: 0.11),
        dark: UIColor(red: 0.369, green: 0.659, blue: 1.000, alpha: 0.18)
    )
    private static let progressTrackColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.000, green: 0.000, blue: 0.000, alpha: 0.10),
        dark: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 0.16)
    )

    private let appIconContainer = UIView()
    private let appIconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let channelPill = UILabel()
    private let statusIconView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let statusLabel = UILabel()
    private let notesContainer = UIView()
    private let notesHeaderLabel = UILabel()
    private let notesBodyLabel = UILabel()
    private let mainStack = UIStackView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true {
            refreshDynamicBorders()
        }
    }

    private func refreshDynamicBorders() {
        let resolvedBorder = MarcoColors.hairlineBorder.resolvedColor(with: traitCollection)
        appIconContainer.applyHairlineBorder(color: resolvedBorder)
        notesContainer.applyHairlineBorder(color: resolvedBorder)
    }

    private static func loadBundleAppIcon() -> UIImage? {
        if let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let name = files.last,
           let img = UIImage(named: name)
        {
            return img
        }
        return UIImage(named: "AppIcon")
    }

    private func setupHierarchy() {
        backgroundColor = MarcoColors.cardSurface
        contentView.backgroundColor = .clear
        selectionStyle = .none
        accessibilityIdentifier = "marco.settings.software_update.summary_card"

        appIconContainer.translatesAutoresizingMaskIntoConstraints = false
        appIconContainer.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
        appIconContainer.applyContinuousCorners(12, clipsToBounds: true)

        appIconImageView.translatesAutoresizingMaskIntoConstraints = false
        if let icon = Self.loadBundleAppIcon() {
            appIconImageView.image = icon
            appIconImageView.contentMode = .scaleAspectFill
        } else {
            appIconImageView.image = MarcoSymbols.image("film.fill", pointSize: 22, weight: .semibold)?
                .withRenderingMode(.alwaysTemplate)
            appIconImageView.tintColor = MarcoColors.accentTint
            appIconImageView.contentMode = .center
        }
        appIconContainer.addSubview(appIconImageView)

        titleLabel.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.numberOfLines = 2

        metaLabel.font = MarcoTypography.monospacedDigits(size: 12.5, weight: .regular)
        metaLabel.textColor = Self.metaTextColor
        metaLabel.numberOfLines = 2

        channelPill.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        channelPill.textColor = Self.channelPillTextColor
        channelPill.backgroundColor = Self.channelPillSurfaceColor
        channelPill.applyContinuousCorners(6, clipsToBounds: true)
        channelPill.isHidden = true

        let titleMetaStack = UIStackView(arrangedSubviews: [titleLabel, metaLabel, channelPill])
        titleMetaStack.axis = .vertical
        titleMetaStack.alignment = .leading
        titleMetaStack.spacing = 4

        statusIconView.translatesAutoresizingMaskIntoConstraints = false
        statusIconView.contentMode = .scaleAspectFit
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        spinner.color = Self.metaTextColor

        let trailingStatusBox = UIView()
        trailingStatusBox.translatesAutoresizingMaskIntoConstraints = false
        trailingStatusBox.addSubview(statusIconView)
        trailingStatusBox.addSubview(spinner)

        let headerRow = UIStackView(arrangedSubviews: [appIconContainer, titleMetaStack, trailingStatusBox])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 14

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.trackTintColor = Self.progressTrackColor
        progressView.progressTintColor = MarcoColors.accentTint
        progressView.layer.cornerRadius = 2
        progressView.clipsToBounds = true
        progressView.isHidden = true

        statusLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        statusLabel.textColor = Self.metaTextColor
        statusLabel.numberOfLines = 0
        statusLabel.accessibilityIdentifier = "marco.settings.software_update.status"

        notesContainer.backgroundColor = Self.notesSurfaceColor
        notesContainer.applyContinuousCorners(12, clipsToBounds: true)
        notesContainer.isHidden = true

        notesHeaderLabel.text = "更新摘要"
        notesHeaderLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        notesHeaderLabel.textColor = MarcoColors.primaryText

        notesBodyLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        notesBodyLabel.textColor = Self.notesBodyTextColor
        notesBodyLabel.numberOfLines = 6
        notesBodyLabel.lineBreakMode = .byTruncatingTail
        notesBodyLabel.accessibilityIdentifier = "marco.settings.software_update.notes"

        let notesStack = UIStackView(arrangedSubviews: [notesHeaderLabel, notesBodyLabel])
        notesStack.translatesAutoresizingMaskIntoConstraints = false
        notesStack.axis = .vertical
        notesStack.spacing = 6
        notesContainer.addSubview(notesStack)

        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.axis = .vertical
        mainStack.spacing = 12
        mainStack.addArrangedSubview(headerRow)
        mainStack.addArrangedSubview(progressView)
        mainStack.addArrangedSubview(statusLabel)
        mainStack.addArrangedSubview(notesContainer)
        contentView.addSubview(mainStack)

        refreshDynamicBorders()

        NSLayoutConstraint.activate([
            appIconContainer.widthAnchor.constraint(equalToConstant: 52),
            appIconContainer.heightAnchor.constraint(equalToConstant: 52),
            appIconImageView.topAnchor.constraint(equalTo: appIconContainer.topAnchor),
            appIconImageView.leadingAnchor.constraint(equalTo: appIconContainer.leadingAnchor),
            appIconImageView.trailingAnchor.constraint(equalTo: appIconContainer.trailingAnchor),
            appIconImageView.bottomAnchor.constraint(equalTo: appIconContainer.bottomAnchor),

            trailingStatusBox.widthAnchor.constraint(equalToConstant: 24),
            trailingStatusBox.heightAnchor.constraint(equalToConstant: 24),
            statusIconView.centerXAnchor.constraint(equalTo: trailingStatusBox.centerXAnchor),
            statusIconView.centerYAnchor.constraint(equalTo: trailingStatusBox.centerYAnchor),
            statusIconView.widthAnchor.constraint(equalToConstant: 22),
            statusIconView.heightAnchor.constraint(equalToConstant: 22),
            spinner.centerXAnchor.constraint(equalTo: trailingStatusBox.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: trailingStatusBox.centerYAnchor),

            progressView.heightAnchor.constraint(equalToConstant: 4),

            notesStack.topAnchor.constraint(equalTo: notesContainer.topAnchor, constant: 12),
            notesStack.leadingAnchor.constraint(equalTo: notesContainer.leadingAnchor, constant: 12),
            notesStack.trailingAnchor.constraint(equalTo: notesContainer.trailingAnchor, constant: -12),
            notesStack.bottomAnchor.constraint(equalTo: notesContainer.bottomAnchor, constant: -12),

            mainStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            mainStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),
        ])
    }

    private func applyStatusTone(_ tone: StatusTone) {
        switch tone {
        case .normal:
            statusLabel.textColor = Self.metaTextColor
        case .success:
            statusLabel.textColor = MarcoColors.success
        case .error:
            statusLabel.textColor = MarcoColors.destructive
        }
    }

    func configure(
        title: String,
        meta: String,
        channelBadge: String?,
        isBusy: Bool,
        isUpdateAvailable: Bool,
        isUpToDate: Bool,
        progress: Float?,
        statusText: String,
        statusTone: StatusTone = .normal,
        releaseNotes: String
    ) {
        titleLabel.text = title
        metaLabel.text = meta

        if let badge = channelBadge, !badge.isEmpty {
            channelPill.text = "  \(badge)  "
            channelPill.isHidden = false
        } else {
            channelPill.isHidden = true
        }

        if isBusy {
            statusIconView.isHidden = true
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
            if isUpdateAvailable {
                statusIconView.image = MarcoSymbols.image("arrow.down.circle.fill", pointSize: 20, weight: .semibold)?
                    .withRenderingMode(.alwaysTemplate)
                statusIconView.tintColor = MarcoColors.accentTint
                statusIconView.isHidden = false
            } else if isUpToDate {
                statusIconView.image = MarcoSymbols.image("checkmark.seal.fill", pointSize: 20, weight: .semibold)?
                    .withRenderingMode(.alwaysTemplate)
                statusIconView.tintColor = MarcoColors.success
                statusIconView.isHidden = false
            } else {
                statusIconView.image = MarcoSymbols.image("info.circle.fill", pointSize: 20, weight: .medium)?
                    .withRenderingMode(.alwaysTemplate)
                statusIconView.tintColor = Self.metaTextColor
                statusIconView.isHidden = false
            }
        }

        if let prog = progress {
            progressView.isHidden = false
            progressView.setProgress(min(max(prog, 0.02), 1.0), animated: true)
        } else {
            progressView.isHidden = true
        }

        applyStatusTone(statusTone)
        statusLabel.text = statusText
        statusLabel.isHidden = statusText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let condensedNotes = AppUpdateService.summarizeReleaseNotes(releaseNotes, maxItems: 4, maxLineLength: 44)
        if !condensedNotes.isEmpty {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 4
            paragraph.paragraphSpacing = 3
            paragraph.lineBreakMode = .byTruncatingTail
            notesBodyLabel.attributedText = NSAttributedString(
                string: condensedNotes,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13.5, weight: .regular),
                    .foregroundColor: Self.notesBodyTextColor,
                    .paragraphStyle: paragraph,
                ]
            )
            notesContainer.isHidden = false
        } else {
            notesBodyLabel.attributedText = nil
            notesContainer.isHidden = true
        }
    }

    func updateLiveDownloadProgress(_ progress: Float, statusText: String, statusTone: StatusTone = .normal) {
        progressView.isHidden = false
        progressView.setProgress(min(max(progress, 0.02), 1.0), animated: false)
        applyStatusTone(statusTone)
        statusLabel.text = statusText
        statusLabel.isHidden = false
    }
}

public final class AboutAndUpdateSettingsViewController: MarcoBaseSettingsTableController {
    private enum UpdateActionRow {
        case summaryCard
        case installTrollStore
        case importSigningTool
        case downloadOnly
        case openBrowserDownload
        case cancelOperation
        case checkForUpdates
        case openOfficialSite
    }

    private enum PostDownloadTarget {
        case none
        case trollStore
        case signingToolShareSheet
    }

    private var activeTask: Task<Void, Never>?
    private var fetchedRelease: AppUpdateRelease?
    private var fetchedRelation: UpdateVersionRelation?
    private var savedIpaUrl: URL?
    private var isChecking = false
    private var isDownloading = false
    private var downloadProgress: Float?
    private var statusText = "自动匹配国内镜像与 GitHub Releases，支持断点续传与校验后一键导入巨魔或轻松签。"
    private var statusTone: SoftwareUpdateSummaryCell.StatusTone = .normal
    private var hasAutoCheckedOnAppear = false
    private var lastProgressPaintTime: TimeInterval = 0
    private var downloadBackgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private var didDisableIdleTimer = false

    public init(store: AppStateStore = .shared) {
        super.init(pageTitle: "软件更新与关于", store: store)
    }

    deinit {
        activeTask?.cancel()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(SoftwareUpdateSummaryCell.self, forCellReuseIdentifier: SoftwareUpdateSummaryCell.reuseIdentifier)
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasAutoCheckedOnAppear && !isChecking && fetchedRelease == nil {
            hasAutoCheckedOnAppear = true
            checkUpdatesNow()
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            activeTask?.cancel()
            activeTask = nil
            endDownloadProtection()
        }
    }

    private static let downloadAwakeOwner = "AboutAndUpdateIpaDownload"

    private func beginDownloadProtection() {
        if !didDisableIdleTimer {
            MarcoScreenAwakeGuard.shared.setAwake(true, owner: Self.downloadAwakeOwner)
            didDisableIdleTimer = true
        }
        if downloadBackgroundTaskId == .invalid {
            downloadBackgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "MarcoMovieIpaUpdateDownload") { [weak self] in
                Task { @MainActor [weak self] in
                    self?.endBackgroundTaskOnly()
                }
            }
        }
    }

    private func endBackgroundTaskOnly() {
        if downloadBackgroundTaskId != .invalid {
            let taskId = downloadBackgroundTaskId
            downloadBackgroundTaskId = .invalid
            UIApplication.shared.endBackgroundTask(taskId)
        }
    }

    private func endDownloadProtection() {
        if didDisableIdleTimer {
            MarcoScreenAwakeGuard.shared.release(owner: Self.downloadAwakeOwner)
            didDisableIdleTimer = false
        }
        endBackgroundTaskOnly()
    }

    private var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.20"
    }

    private var currentBuildNumber: Int {
        if let raw = Bundle.main.infoDictionary?["CFBundleVersion"] as? String, let n = Int(raw) {
            return n
        }
        return 127
    }

    private var isBusy: Bool {
        isChecking || isDownloading
    }

    private var hasDownloadableRelease: Bool {
        guard let release = fetchedRelease, fetchedRelation != .aheadOfChannel else { return false }
        return !release.downloadUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var softwareUpdateRows: [UpdateActionRow] {
        var rows: [UpdateActionRow] = [.summaryCard]
        if hasDownloadableRelease && !isBusy {
            rows.append(.installTrollStore)
            rows.append(.importSigningTool)
            rows.append(.downloadOnly)
            rows.append(.openBrowserDownload)
        }
        if isBusy {
            rows.append(.cancelOperation)
        } else {
            rows.append(.checkForUpdates)
        }
        rows.append(.openOfficialSite)
        return rows
    }

    private func formattedRemoteVersion(_ release: AppUpdateRelease) -> String {
        if release.buildNumber > 0 {
            return "v\(release.version) (\(release.buildNumber))"
        }
        return "v\(release.version)"
    }

    private func friendlyNetworkErrorDescription(_ error: Error) -> String {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain {
            switch nsErr.code {
            case NSURLErrorTimedOut:
                return "请求超时（GitHub 下载线路较慢）"
            case NSURLErrorNetworkConnectionLost:
                return "网络连接意外中断"
            case NSURLErrorNotConnectedToInternet:
                return "当前无网络连接"
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return "域名解析失败"
            case NSURLErrorCannotConnectToHost:
                return "无法连接到下载服务器"
            default:
                break
            }
        }
        return error.localizedDescription
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "软件更新"
        case 1: return "数据备份与覆盖升级迁移"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "已下载并校验的 IPA 保存在「文件 → 我的 iPhone / iPad → Marco Movie → Updates」，支持断点续传并可随时导入 TrollStore 巨魔商店、轻松签（ESign）或其他自签工具。"
        }
        return "免责与合规工具声明（GPL-3.0）：本应用为纯原生 UIKit 本地播放器与媒体库客户端，不内置、不提供、不托管任何影视内容或片源。"
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return softwareUpdateRows.count
        case 1: return 2
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let row = softwareUpdateRows[indexPath.row]
            switch row {
            case .summaryCard:
                let cell = tableView.dequeueReusableCell(
                    withIdentifier: SoftwareUpdateSummaryCell.reuseIdentifier,
                    for: indexPath
                ) as! SoftwareUpdateSummaryCell
                configureSummaryCell(cell)
                return cell

            case .installTrollStore:
                let title = savedIpaUrl != nil ? "用巨魔（TrollStore）安装更新" : "下载并用巨魔（TrollStore）更新"
                let cell = makeActionRowCell(
                    title: title,
                    symbolName: "arrow.down.app.fill",
                    tintColor: MarcoColors.accentTint,
                    accessory: .none
                )
                cell.accessibilityIdentifier = "marco.settings.software_update.trollstore"
                return cell

            case .importSigningTool:
                let title = savedIpaUrl != nil ? "导入轻松签 / 用其他应用打开" : "下载并导入轻松签 / 自签工具"
                let cell = makeActionRowCell(
                    title: title,
                    symbolName: "square.and.arrow.up",
                    tintColor: MarcoColors.accentTint,
                    accessory: .none
                )
                cell.accessibilityIdentifier = "marco.settings.software_update.esign_share"
                return cell

            case .downloadOnly:
                let title = savedIpaUrl != nil ? "校验已下载 IPA" : "仅下载 IPA 到本地"
                return makeActionRowCell(
                    title: title,
                    symbolName: "arrow.down.doc",
                    tintColor: MarcoColors.primaryText,
                    accessory: .none
                )

            case .openBrowserDownload:
                return makeActionRowCell(
                    title: "浏览器下载安装包",
                    symbolName: "safari",
                    tintColor: MarcoColors.primaryText,
                    accessory: .disclosureIndicator
                )

            case .cancelOperation:
                return makeActionRowCell(
                    title: "取消",
                    symbolName: "xmark.circle",
                    tintColor: MarcoColors.destructive,
                    accessory: .none
                )

            case .checkForUpdates:
                let title = fetchedRelease == nil ? "检查版本更新" : "重新检查更新"
                return makeActionRowCell(
                    title: title,
                    symbolName: "arrow.clockwise",
                    tintColor: MarcoColors.accentTint,
                    accessory: .none
                )

            case .openOfficialSite:
                return makeActionRowCell(
                    title: "打开官方下载站",
                    symbolName: "globe",
                    tintColor: MarcoColors.primaryText,
                    accessory: .disclosureIndicator
                )
            }
        }

        if indexPath.row == 0 {
            let cell = makeSubtitleCell(
                title: "一键导出备份文件（.json）",
                subtitle: "更新前推荐先导出配置、收藏与观影记录备份，支持保存至「文件」或隔空投送",
                accessory: .disclosureIndicator
            )
            cell.textLabel?.textColor = MarcoColors.accentTint
            cell.imageView?.image = MarcoSymbols.image("square.and.arrow.up", pointSize: 16, weight: .semibold)?
                .withRenderingMode(.alwaysTemplate)
            cell.imageView?.tintColor = MarcoColors.accentTint
            cell.accessibilityIdentifier = "marco.settings.about.export_backup"
            return cell
        }

        let report = store.lastMigrationReport
        let summary: String
        if let r = report, r.performed {
            summary = "已自动迁移：\(r.subscriptionsMigrated) 订阅 · \(r.watchHistoryMigrated) 历史 · \(r.favoritesMigrated) 收藏 · \(r.credentialsMigrated) 密钥凭证 · \(r.downloadsMigrated) 离线记录"
        } else {
            summary = "已完成首次启动检测，老版本订阅、收藏、网盘及 WebDAV 凭证均无缝保留。"
        }
        let c = makeSubtitleCell(title: "覆盖升级无损迁移引擎", subtitle: summary)
        c.selectionStyle = .none
        return c
    }

    private func makeActionRowCell(
        title: String,
        symbolName: String,
        tintColor: UIColor,
        accessory: UITableViewCell.AccessoryType
    ) -> UITableViewCell {
        let cell = makeValueCell(title: title, detail: nil, accessory: accessory)
        cell.textLabel?.textColor = tintColor
        cell.imageView?.image = MarcoSymbols.image(symbolName, pointSize: 15, weight: .semibold)?
            .withRenderingMode(.alwaysTemplate)
        cell.imageView?.tintColor = tintColor
        return cell
    }

    private func configureSummaryCell(_ cell: SoftwareUpdateSummaryCell) {
        let curVer = currentVersionString
        let curBuild = currentBuildNumber
        let isIos14Pkg = fetchedRelease?.downloadUrl.hasSuffix("-ios14-unsigned.ipa")
            ?? AppUpdateService.prefersIos14CompatPackage()
        let channelLabel = isIos14Pkg ? "iOS 14.0+ 兼容通道" : "iOS 15+ 原生通道"

        let title: String
        let meta: String
        let isUpdateAvail = (fetchedRelation == .updateAvailable)
        let isUpToDate = (fetchedRelation == .upToDate || fetchedRelation == .aheadOfChannel)

        if isChecking {
            title = "正在检查软件更新…"
            meta = "当前版本 v\(curVer) (\(curBuild))"
        } else if let release = fetchedRelease {
            let remoteLabel = formattedRemoteVersion(release)
            if isUpdateAvail {
                title = "Marco Movie v\(release.version)"
                let datePart = release.publishedAt.isEmpty ? "" : " · \(String(release.publishedAt.prefix(10)))"
                meta = "当前 v\(curVer) (\(curBuild)) → 新版 \(remoteLabel)\(datePart)"
            } else {
                title = "Marco Movie 已是最新版本"
                meta = "当前版本 v\(curVer) (\(curBuild)) · 通道最新 \(remoteLabel)"
            }
        } else {
            title = "Marco Movie iOS / iPadOS"
            meta = "当前版本 v\(curVer) (\(curBuild))"
        }

        cell.configure(
            title: title,
            meta: meta,
            channelBadge: channelLabel,
            isBusy: isBusy,
            isUpdateAvailable: isUpdateAvail,
            isUpToDate: isUpToDate,
            progress: isDownloading ? (downloadProgress ?? 0.05) : nil,
            statusText: statusText,
            statusTone: statusTone,
            releaseNotes: fetchedRelease?.releaseNotes ?? ""
        )
    }

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tappedCell = tableView.cellForRow(at: indexPath)

        if indexPath.section == 1 {
            if indexPath.row == 0 {
                MarcoHaptics.selection()
                exportBackupFileNow(sourceView: tappedCell)
            }
            return
        }

        let row = softwareUpdateRows[indexPath.row]
        switch row {
        case .summaryCard:
            break
        case .installTrollStore:
            MarcoHaptics.selection()
            handleInstallWithTrollStore(sourceView: tappedCell)
        case .importSigningTool:
            MarcoHaptics.selection()
            handleImportIntoSigningTool(sourceView: tappedCell)
        case .downloadOnly:
            MarcoHaptics.selection()
            startVerifiedIpaDownload(postAction: .none, sourceView: tappedCell)
        case .openBrowserDownload:
            if let raw = fetchedRelease?.downloadUrl, let url = URL(string: raw) {
                openExternalUrlOrCopy(url)
            }
        case .cancelOperation:
            MarcoHaptics.light()
            cancelActiveOperation()
        case .checkForUpdates:
            MarcoHaptics.selection()
            checkUpdatesNow()
        case .openOfficialSite:
            if let url = URL(string: AppUpdateService.officialDownloadPageUrl) {
                openExternalUrlOrCopy(url)
            }
        }
    }

    private func updatesStorageDirectory() throws -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("Updates", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func cancelActiveOperation() {
        let wasDownloading = isDownloading
        activeTask?.cancel()
        activeTask = nil
        isChecking = false
        isDownloading = false
        downloadProgress = nil
        endDownloadProtection()
        statusTone = .normal
        if wasDownloading,
           let release = fetchedRelease,
           let dir = try? updatesStorageDirectory()
        {
            let partial = AppUpdateService.partialDownloadBytes(for: release, in: dir)
            if partial > 0 {
                let mb = Double(partial) / 1_048_576.0
                statusText = String(format: "已暂停下载（已保留 %.1f MB 进度），再次点击可继续断点续传。", mb)
            } else {
                statusText = "已取消当前操作，可重新检查或下载。"
            }
        } else {
            statusText = "已取消当前操作，可重新检查或下载。"
        }
        tableView.reloadSections(IndexSet(integer: 0), with: .automatic)
    }

    private func checkUpdatesNow() {
        activeTask?.cancel()
        isChecking = true
        isDownloading = false
        downloadProgress = nil
        savedIpaUrl = nil
        statusTone = .normal
        statusText = "正在连接国内镜像与 GitHub Releases 检查更新…"
        tableView.reloadSections(IndexSet(integer: 0), with: .none)

        let ver = currentVersionString
        let build = currentBuildNumber
        let service = store.appUpdateService

        activeTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let outcome = try await service.checkForUpdate(
                    currentVersion: ver,
                    currentBuild: build
                )
                guard !Task.isCancelled else { return }
                self.fetchedRelease = outcome.release
                self.fetchedRelation = outcome.relation
                self.isChecking = false
                self.statusTone = .normal
                let hasUrl = !outcome.release.downloadUrl
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
                switch outcome.relation {
                case .updateAvailable:
                    let versionLabel = self.formattedRemoteVersion(outcome.release)
                    if hasUrl {
                        self.statusText = "发现新版本 \(versionLabel)，可直接下载并导入巨魔或轻松签。"
                    } else {
                        self.statusText = "发现新版本 \(versionLabel)，请前往官方下载站手动下载并覆盖安装（本地配置与收藏完整保留）。"
                    }
                case .upToDate:
                    if hasUrl {
                        self.statusText = "您的 Marco Movie 已是最新版本，也可随时重新下载安装包备份或覆盖安装。"
                    } else {
                        self.statusText = "您的 Marco Movie 已是最新版本。"
                    }
                case .aheadOfChannel:
                    self.statusText = "您的 Marco Movie 已是最新版本（高于当前在线通道版本）。"
                }
                self.tableView.reloadSections(IndexSet(integer: 0), with: .automatic)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.isChecking = false
                self.statusTone = .error
                self.statusText = "暂时无法取得更新信息：\(self.friendlyNetworkErrorDescription(error))。请重试或前往官方下载站。"
                self.tableView.reloadSections(IndexSet(integer: 0), with: .automatic)
            }
        }
    }

    private func handleInstallWithTrollStore(sourceView: UIView?) {
        if let fileUrl = savedIpaUrl, FileManager.default.fileExists(atPath: fileUrl.path) {
            launchTrollStoreOrFallbackShare(fileUrl: fileUrl, sourceView: sourceView)
            return
        }
        startVerifiedIpaDownload(postAction: .trollStore, sourceView: sourceView)
    }

    private func handleImportIntoSigningTool(sourceView: UIView?) {
        if let fileUrl = savedIpaUrl, FileManager.default.fileExists(atPath: fileUrl.path) {
            shareLocalIpaFile(fileUrl, forTrollStore: false, sourceView: sourceView)
            return
        }
        startVerifiedIpaDownload(postAction: .signingToolShareSheet, sourceView: sourceView)
    }

    private func startVerifiedIpaDownload(postAction: PostDownloadTarget, sourceView: UIView?) {
        guard let release = fetchedRelease, !isDownloading else { return }
        activeTask?.cancel()
        isDownloading = true
        isChecking = false
        downloadProgress = 0.02
        lastProgressPaintTime = 0
        statusTone = .normal
        if let dir = try? updatesStorageDirectory() {
            let resumedBytes = AppUpdateService.partialDownloadBytes(for: release, in: dir)
            if resumedBytes > 0 {
                statusText = String(format: "正在从 %.1f MB 继续断点续传安装包…", Double(resumedBytes) / 1_048_576.0)
            } else {
                statusText = "正在连接已发布的 IPA 安装包…"
            }
        } else {
            statusText = "正在连接已发布的 IPA 安装包…"
        }
        beginDownloadProtection()
        tableView.reloadSections(IndexSet(integer: 0), with: .none)

        let service = store.appUpdateService
        activeTask = Task { [weak self] in
            guard let self = self else { return }
            defer { self.endDownloadProtection() }
            do {
                let targetDir = try self.updatesStorageDirectory()
                let verifiedUrl = try await service.downloadVerifiedIpa(
                    release: release,
                    destinationDirectory: targetDir,
                    onProgress: { [weak self] prog in
                        Task { @MainActor [weak self] in
                            self?.handleDownloadProgress(prog)
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                self.isDownloading = false
                self.downloadProgress = nil
                self.savedIpaUrl = verifiedUrl
                self.statusTone = .success
                self.statusText = "IPA 已下载并通过 SHA-256 完整性校验，可一键导入巨魔（TrollStore）或轻松签等签名工具。"
                self.tableView.reloadSections(IndexSet(integer: 0), with: .automatic)

                switch postAction {
                case .trollStore:
                    self.launchTrollStoreOrFallbackShare(fileUrl: verifiedUrl, sourceView: sourceView)
                case .signingToolShareSheet:
                    self.shareLocalIpaFile(verifiedUrl, forTrollStore: false, sourceView: sourceView)
                case .none:
                    break
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.isDownloading = false
                self.downloadProgress = nil
                self.statusTone = .error
                let reason = self.friendlyNetworkErrorDescription(error)
                let savedBytes = (try? self.updatesStorageDirectory()).map {
                    AppUpdateService.partialDownloadBytes(for: release, in: $0)
                } ?? 0
                if savedBytes > 0 {
                    let savedMbText = String(format: "%.1f", Double(savedBytes) / 1_048_576.0)
                    self.statusText = "下载未完成（已保留 \(savedMbText) MB 进度）：\(reason)。点击上方按钮可继续断点续传，或使用浏览器下载。"
                } else {
                    self.statusText = "下载未完成：\(reason)。请重试或使用浏览器下载。"
                }
                self.tableView.reloadSections(IndexSet(integer: 0), with: .automatic)
            }
        }
    }

    private func handleDownloadProgress(_ prog: UpdateDownloadProgress) {
        guard isDownloading else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let isFinal = prog.isVerifyingSha256
            || prog.retryAttempt > 0
            || (prog.totalBytesExpected > 0 && prog.bytesWritten >= prog.totalBytesExpected)
        if !isFinal && (now - lastProgressPaintTime) < 0.12 {
            return
        }
        lastProgressPaintTime = now

        let fraction = Float(prog.fractionCompleted ?? 0.05)
        downloadProgress = prog.isVerifyingSha256 ? 1.0 : fraction
        statusTone = .normal
        if prog.isVerifyingSha256 {
            statusText = "下载完成，正在校验安装包 SHA-256 完整性…"
        } else if prog.retryAttempt > 0 {
            let recMb = Double(prog.bytesWritten) / 1_048_576.0
            let totalRetries = max(1, prog.maxRetries)
            if prog.totalBytesExpected > 0 {
                let totMb = Double(prog.totalBytesExpected) / 1_048_576.0
                statusText = String(
                    format: "网络波动，正在自动断点续传（第 %d/%d 次 · %.1f / %.1f MB）…",
                    prog.retryAttempt,
                    totalRetries,
                    recMb,
                    totMb
                )
            } else if prog.bytesWritten > 0 {
                statusText = String(
                    format: "网络波动，正在自动断点续传（第 %d/%d 次 · 已下 %.1f MB）…",
                    prog.retryAttempt,
                    totalRetries,
                    recMb
                )
            } else {
                statusText = "连接超时，正在自动重连（第 \(prog.retryAttempt)/\(totalRetries) 次）…"
            }
        } else if prog.totalBytesExpected > 0 {
            let recMb = Double(prog.bytesWritten) / 1_048_576.0
            let totMb = Double(prog.totalBytesExpected) / 1_048_576.0
            statusText = String(format: "正在下载安装包 %.1f / %.1f MB…", recMb, totMb)
        } else {
            let recMb = Double(prog.bytesWritten) / 1_048_576.0
            statusText = String(format: "正在下载安装包 %.1f MB…", recMb)
        }

        if let summaryCell = tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? SoftwareUpdateSummaryCell {
            summaryCell.updateLiveDownloadProgress(downloadProgress ?? 0.05, statusText: statusText, statusTone: statusTone)
        }
    }

    private func launchTrollStoreOrFallbackShare(fileUrl: URL, sourceView: UIView?) {
        let localTrollUrl = try? AppUpdateService.trollStoreInstallUrl(for: fileUrl)
        let remoteTrollUrl: URL? = {
            guard let raw = fetchedRelease?.downloadUrl, let remote = URL(string: raw) else { return nil }
            return try? AppUpdateService.trollStoreInstallUrl(for: remote)
        }()

        if let trollUrl = localTrollUrl, UIApplication.shared.canOpenURL(trollUrl) {
            UIApplication.shared.open(trollUrl, options: [:]) { [weak self] opened in
                guard let self = self else { return }
                if opened {
                    self.statusText = "已请求巨魔（TrollStore）打开本地已校验 IPA，请在巨魔中确认安装。"
                    self.tableView.reloadRows(at: [IndexPath(row: 0, section: 0)], with: .none)
                } else if let fallbackRemote = remoteTrollUrl, UIApplication.shared.canOpenURL(fallbackRemote) {
                    UIApplication.shared.open(fallbackRemote, options: [:]) { [weak self] openedRemote in
                        if !openedRemote {
                            self?.shareLocalIpaFile(fileUrl, forTrollStore: true, sourceView: sourceView)
                        }
                    }
                } else {
                    self.shareLocalIpaFile(fileUrl, forTrollStore: true, sourceView: sourceView)
                }
            }
            return
        }

        if let fallbackRemote = remoteTrollUrl, UIApplication.shared.canOpenURL(fallbackRemote) {
            UIApplication.shared.open(fallbackRemote, options: [:]) { [weak self] opened in
                if !opened {
                    self?.shareLocalIpaFile(fileUrl, forTrollStore: true, sourceView: sourceView)
                }
            }
            return
        }

        shareLocalIpaFile(fileUrl, forTrollStore: true, sourceView: sourceView)
    }

    private func shareLocalIpaFile(_ fileUrl: URL, forTrollStore: Bool, sourceView: UIView?) {
        statusText = forTrollStore
            ? "请在系统菜单中选择 TrollStore（巨魔），使用本地已校验 IPA 完成更新。"
            : "请在系统菜单中选择轻松签（ESign）或其他签名工具，导入本地 IPA 后签名安装。"
        tableView.reloadRows(at: [IndexPath(row: 0, section: 0)], with: .none)

        let activityVC = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
        anchorPopover(activityVC.popoverPresentationController, to: sourceView)
        present(activityVC, animated: true)
    }

    private func openExternalUrlOrCopy(_ url: URL) {
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            guard let self = self, !opened else { return }
            UIPasteboard.general.string = url.absoluteString
            self.statusText = "已复制下载地址到剪贴板，请粘贴到 Safari 浏览器打开。"
            self.tableView.reloadRows(at: [IndexPath(row: 0, section: 0)], with: .none)
        }
    }
}
