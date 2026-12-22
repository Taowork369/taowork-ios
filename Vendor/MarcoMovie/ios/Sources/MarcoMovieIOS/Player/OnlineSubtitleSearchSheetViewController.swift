// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Online Subtitle Search Sheet & Subtitle Provider API Configuration Controller

import MarcoIOSCore
import UIKit

// MARK: - Online Subtitle API Configuration Controller (Shared by Settings & Player Sheet)

public final class OnlineSubtitleApiConfigViewController: UITableViewController {
    private let store: AppStateStore
    private let isPrivateSpace: Bool
    private let subtitleService: OnlineSubtitleSearchService
    public var onCredentialsChanged: (() -> Void)?

    private var isTestingConnectivity: Bool = false
    private var connectivitySummary: String = "点击验证当前已配置的字幕站 API 连通性"
    private var connectivityTask: Task<Void, Never>?

    public init(
        store: AppStateStore = .shared,
        isPrivateSpace: Bool? = nil,
        subtitleService: OnlineSubtitleSearchService = OnlineSubtitleSearchService()
    ) {
        self.store = store
        self.isPrivateSpace = isPrivateSpace ?? store.isPrivacySpaceUnlocked
        self.subtitleService = subtitleService
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        connectivityTask?.cancel()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "在线字幕 API 配置"
        view.backgroundColor = MarcoColors.canvasBackground
        tableView.backgroundColor = MarcoColors.canvasBackground
        tableView.accessibilityIdentifier = "marco.subtitle_api_config.table"

        if navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "完成",
                style: .done,
                target: self,
                action: #selector(handleClose)
            )
        }
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    private func currentCredentials() -> OnlineSubtitleCredentials {
        OnlineSubtitleCredentials.load(from: store.storage, isPrivateSpace: isPrivateSpace)
    }

    private func maskedSecret(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "未配置" }
        if trimmed.count <= 6 { return "已配置（••••）" }
        return "\(trimmed.prefix(3))••••\(trimmed.suffix(3))"
    }

    // MARK: - UITableViewDataSource

    public override func numberOfSections(in tableView: UITableView) -> Int { 4 }

    public override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "射手网 (ASSRT)"
        case 1: return "OpenSubtitles REST API v1"
        case 2: return "自定义字幕搜索 API（可选）"
        case 3: return "连通性检查"
        default: return nil
        }
    }

    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "填写 ASSRT Token 后即可在线检索并自动解包中英双语 / 简体 / 繁体字幕（密钥仅安全保存在本机系统钥匙串）。"
        case 1:
            return "填写 OpenSubtitles Api-Key 后可检索多语种外挂字幕；仅在您点选下载具体字幕时才消耗下载配额。"
        case 2:
            return "支持自建或兼容字幕聚合接口（GET 请求自动附加 ?q=&year=&season=&episode=，返回包含 results/data/subs 数组的 JSON）。"
        case 3:
            return isPrivateSpace
                ? "隐私空间已启用外部网络熔断，退出隐私空间后可在线检索字幕。"
                : "配置任意一个字幕 API 后，在播放器「字幕/弹幕 → 在线搜索字幕…」中即可一键搜索并挂载。"
        default:
            return nil
        }
    }

    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return 1
        case 2: return 2
        case 3: return 1
        default: return 0
        }
    }

    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let creds = currentCredentials()
        switch indexPath.section {
        case 0:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = "ASSRT Token"
            cell.textLabel?.textColor = MarcoColors.primaryText
            cell.detailTextLabel?.text = maskedSecret(creds.assrtToken)
            cell.detailTextLabel?.textColor = creds.assrtToken.isEmpty ? MarcoColors.tertiaryText : MarcoColors.success
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityIdentifier = "marco.subtitle_api_config.assrt"
            return cell

        case 1:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = "OpenSubtitles API Key"
            cell.textLabel?.textColor = MarcoColors.primaryText
            cell.detailTextLabel?.text = maskedSecret(creds.openSubtitlesApiKey)
            cell.detailTextLabel?.textColor = creds.openSubtitlesApiKey.isEmpty ? MarcoColors.tertiaryText : MarcoColors.success
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityIdentifier = "marco.subtitle_api_config.opensubtitles"
            return cell

        case 2:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.textColor = MarcoColors.primaryText
            cell.accessoryType = .disclosureIndicator
            if indexPath.row == 0 {
                cell.textLabel?.text = "搜索接口 URL"
                cell.detailTextLabel?.text = creds.customApiUrl.isEmpty ? "未配置" : creds.customApiUrl
                cell.detailTextLabel?.textColor = creds.customApiUrl.isEmpty ? MarcoColors.tertiaryText : MarcoColors.accentTint
                cell.accessibilityIdentifier = "marco.subtitle_api_config.custom_url"
            } else {
                cell.textLabel?.text = "接口 API Key（选填）"
                cell.detailTextLabel?.text = maskedSecret(creds.customApiKey)
                cell.detailTextLabel?.textColor = creds.customApiKey.isEmpty ? MarcoColors.tertiaryText : MarcoColors.success
                cell.accessibilityIdentifier = "marco.subtitle_api_config.custom_key"
            }
            return cell

        default:
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = isTestingConnectivity ? "正在测试字幕 API 连通性…" : "测试已配置的字幕 API"
            cell.textLabel?.textColor = MarcoColors.accentTint
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = connectivitySummary
            cell.detailTextLabel?.textColor = MarcoColors.secondaryText
            cell.detailTextLabel?.numberOfLines = 4
            if isTestingConnectivity {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
            } else {
                cell.accessoryView = nil
                cell.accessoryType = .none
            }
            cell.accessibilityIdentifier = "marco.subtitle_api_config.test_button"
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let creds = currentCredentials()
        switch indexPath.section {
        case 0:
            promptCredentialEdit(
                title: "配置射手网 (ASSRT) Token",
                message: "输入您在 ASSRT 申请的 API Token（留空保存即清除）。",
                placeholder: "输入 ASSRT Token",
                currentValue: creds.assrtToken,
                isSecure: true,
                keyboardType: .asciiCapable
            ) { [weak self] value in
                guard let self = self else { return }
                self.store.storage.saveAssrtApiToken(value, isPrivateSpace: self.isPrivateSpace)
                self.notifyUpdated()
            }

        case 1:
            promptCredentialEdit(
                title: "配置 OpenSubtitles API Key",
                message: "输入 OpenSubtitles REST API v1 的 Api-Key（留空保存即清除）。",
                placeholder: "输入 OpenSubtitles API Key",
                currentValue: creds.openSubtitlesApiKey,
                isSecure: true,
                keyboardType: .asciiCapable
            ) { [weak self] value in
                guard let self = self else { return }
                self.store.storage.saveOpenSubtitlesApiKey(value, isPrivateSpace: self.isPrivateSpace)
                self.notifyUpdated()
            }

        case 2:
            if indexPath.row == 0 {
                promptCredentialEdit(
                    title: "配置自定义字幕搜索接口",
                    message: "输入支持 http/https 的字幕搜索接口地址（留空保存即清除）。",
                    placeholder: "https://subtitle.example/search",
                    currentValue: creds.customApiUrl,
                    isSecure: false,
                    keyboardType: .URL
                ) { [weak self] value in
                    guard let self = self else { return }
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty,
                       (try? OnlineSubtitleSearchService.validateDownloadUrl(trimmed, allowPrivateNetwork: true)) == nil
                    {
                        self.showAlert(title: "接口地址格式无效", message: "请输入以 http:// 或 https:// 开头的合法 URL。")
                        return
                    }
                    self.store.storage.saveCustomSubtitleApiUrl(trimmed, isPrivateSpace: self.isPrivateSpace)
                    self.notifyUpdated()
                }
            } else {
                promptCredentialEdit(
                    title: "配置自定义接口 API Key（选填）",
                    message: "若您的自定义字幕服务需要鉴权，请求将自动携带 Authorization: Bearer 与 X-API-Key 请求头。",
                    placeholder: "输入自定义 API Key（可留空）",
                    currentValue: creds.customApiKey,
                    isSecure: true,
                    keyboardType: .asciiCapable
                ) { [weak self] value in
                    guard let self = self else { return }
                    self.store.storage.saveCustomSubtitleApiKey(value, isPrivateSpace: self.isPrivateSpace)
                    self.notifyUpdated()
                }
            }

        case 3:
            runConnectivityCheck()

        default:
            break
        }
    }

    private func promptCredentialEdit(
        title: String,
        message: String,
        placeholder: String,
        currentValue: String,
        isSecure: Bool,
        keyboardType: UIKeyboardType,
        onSave: @escaping (String) -> Void
    ) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = placeholder
            tf.text = currentValue
            tf.isSecureTextEntry = isSecure
            tf.keyboardType = keyboardType
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if !currentValue.isEmpty {
            alert.addAction(UIAlertAction(title: "清除", style: .destructive) { _ in
                MarcoHaptics.light()
                onSave("")
            })
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak alert] _ in
            MarcoHaptics.success()
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            onSave(text)
        })
        present(alert, animated: true)
    }

    private func notifyUpdated() {
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        tableView.reloadData()
        onCredentialsChanged?()
    }

    private func runConnectivityCheck() {
        guard !isTestingConnectivity else { return }
        let creds = currentCredentials()
        guard creds.hasAnyConfigured else {
            showAlert(title: "尚未配置任何字幕 API", message: "请先在上方填写至少一个字幕站的 Token / API Key 或自定义接口地址。")
            return
        }
        isTestingConnectivity = true
        connectivitySummary = "正在探测接口响应…"
        tableView.reloadSections(IndexSet(integer: 3), with: .none)

        let service = subtitleService
        let priv = isPrivateSpace
        connectivityTask?.cancel()
        connectivityTask = Task { [weak self] in
            let statuses = await service.testConnectivity(credentials: creds, isPrivateSpace: priv)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.isTestingConnectivity = false
                let lines = statuses
                    .filter { $0.isConfigured || priv }
                    .map { st in
                        let mark = st.isReachable ? "✓" : "✕"
                        return "\(mark) \(st.provider.shortLabel)：\(st.message)"
                    }
                self.connectivitySummary = lines.isEmpty ? "无已配置接口" : lines.joined(separator: "\n")
                let anyOk = statuses.contains { $0.isReachable }
                if anyOk { MarcoHaptics.success() } else { MarcoHaptics.warning() }
                self.tableView.reloadSections(IndexSet(integer: 3), with: .none)
            }
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - Online Subtitle Search Sheet (Player Modal)

public final class OnlineSubtitleSearchSheetViewController: UIViewController,
    UISearchBarDelegate,
    UITableViewDataSource,
    UITableViewDelegate
{
    private let store: AppStateStore
    private let initialQuery: String
    private let videoYear: String
    private let seasonNumber: Int?
    private let episodeIndex: Int?
    private let isPrivateSpace: Bool
    private let subtitleService: OnlineSubtitleSearchService
    private let onSelectSubtitle: (OnlineSubtitleDownloadResult) -> Void

    private var selectedProviderFilter: OnlineSubtitleProvider? = nil // nil == all configured
    private var candidates: [OnlineSubtitleCandidate] = []
    private var lastReports: [OnlineSubtitleProviderSearchReport] = []
    private var isSearching: Bool = false
    private var downloadingCandidateId: String?
    private var searchTask: Task<Void, Never>?
    private var downloadTask: Task<Void, Never>?
    private var searchGeneration: UInt64 = 0
    private var needsRefreshOnAppear: Bool = false
    public var onDismiss: (() -> Void)?

    private let searchBar = UISearchBar()
    private let providerScroll = UIScrollView()
    private let providerStack = UIStackView()
    private let statusLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    // Empty / onboarding overlay
    private let emptyContainer = UIStackView()
    private let emptyIconView = UIImageView()
    private let emptyTitleLabel = UILabel()
    private let emptySubtitleLabel = UILabel()
    private let emptyConfigButton = UIButton(type: .system)

    public init(
        store: AppStateStore = .shared,
        rawTitle: String,
        year: String = "",
        seasonNumber: Int? = nil,
        episodeIndex: Int? = nil,
        isPrivateSpace: Bool = false,
        subtitleService: OnlineSubtitleSearchService = OnlineSubtitleSearchService(),
        onSelectSubtitle: @escaping (OnlineSubtitleDownloadResult) -> Void
    ) {
        self.store = store
        let parsed = CanonicalTitleCleaner.parse(rawTitle, year: year.isEmpty ? nil : year)
        self.initialQuery = parsed.cleanedTitle.isEmpty
            ? rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            : parsed.cleanedTitle
        self.videoYear = !year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? year.trimmingCharacters(in: .whitespacesAndNewlines)
            : (parsed.extractedYear ?? "")
        self.seasonNumber = seasonNumber
        self.episodeIndex = episodeIndex
        self.isPrivateSpace = isPrivateSpace
        self.subtitleService = subtitleService
        self.onSelectSubtitle = onSelectSubtitle
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        searchTask?.cancel()
        downloadTask?.cancel()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "在线搜索字幕"
        view.backgroundColor = MarcoColors.canvasBackground
        view.accessibilityIdentifier = "marco.online_subtitle.sheet"

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "关闭",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )
        let apiConfigItem = UIBarButtonItem(
            title: "API 配置",
            style: .plain,
            target: self,
            action: #selector(openApiConfig)
        )
        apiConfigItem.accessibilityIdentifier = "marco.online_subtitle.api_config_button"
        navigationItem.rightBarButtonItem = apiConfigItem

        setupLayout()
        searchBar.text = initialQuery
        rebuildProviderChips()
        refreshEmptyStateAndSearchIfReady(autoTriggerSearch: true)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if needsRefreshOnAppear {
            needsRefreshOnAppear = false
            selectedProviderFilter = nil
            rebuildProviderChips()
            refreshEmptyStateAndSearchIfReady(autoTriggerSearch: true)
        }
    }

    private func setupLayout() {
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "输入剧名或英文原名搜索字幕…"
        searchBar.returnKeyType = .search
        searchBar.delegate = self
        searchBar.accessibilityIdentifier = "marco.online_subtitle.search_bar"
        view.addSubview(searchBar)

        providerScroll.translatesAutoresizingMaskIntoConstraints = false
        providerScroll.showsHorizontalScrollIndicator = false
        providerScroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(providerScroll)

        providerStack.translatesAutoresizingMaskIntoConstraints = false
        providerStack.axis = .horizontal
        providerStack.spacing = 7
        providerStack.alignment = .center
        providerScroll.addSubview(providerStack)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = MarcoTypography.caption
        statusLabel.textColor = MarcoColors.secondaryText
        statusLabel.numberOfLines = 2
        view.addSubview(statusLabel)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = MarcoColors.canvasBackground
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        view.addSubview(tableView)

        emptyContainer.translatesAutoresizingMaskIntoConstraints = false
        emptyContainer.axis = .vertical
        emptyContainer.spacing = 10
        emptyContainer.alignment = .center
        emptyContainer.isHidden = true

        emptyIconView.image = MarcoSymbols.image(
            "captions.bubble",
            pointSize: 40,
            weight: .regular,
            hierarchicalColor: MarcoColors.tertiaryText
        )
        emptyIconView.contentMode = .scaleAspectFit

        emptyTitleLabel.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        emptyTitleLabel.textColor = MarcoColors.primaryText
        emptyTitleLabel.textAlignment = .center

        emptySubtitleLabel.font = MarcoTypography.cardSubtitle
        emptySubtitleLabel.textColor = MarcoColors.secondaryText
        emptySubtitleLabel.textAlignment = .center
        emptySubtitleLabel.numberOfLines = 4

        emptyConfigButton.setTitle("去配置字幕 API", for: .normal)
        emptyConfigButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        emptyConfigButton.setTitleColor(.white, for: .normal)
        emptyConfigButton.backgroundColor = MarcoColors.accentTint
        emptyConfigButton.applyContinuousCorners(16)
        emptyConfigButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        emptyConfigButton.accessibilityIdentifier = "marco.online_subtitle.onboarding_config_btn"
        emptyConfigButton.addTarget(self, action: #selector(openApiConfig), for: .touchUpInside)

        emptyContainer.addArrangedSubview(emptyIconView)
        emptyContainer.addArrangedSubview(emptyTitleLabel)
        emptyContainer.addArrangedSubview(emptySubtitleLabel)
        emptyContainer.addArrangedSubview(emptyConfigButton)
        view.addSubview(emptyContainer)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: guide.topAnchor, constant: 2),
            searchBar.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),

            providerScroll.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 4),
            providerScroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            providerScroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            providerScroll.heightAnchor.constraint(equalToConstant: 34),

            providerStack.topAnchor.constraint(equalTo: providerScroll.topAnchor),
            providerStack.bottomAnchor.constraint(equalTo: providerScroll.bottomAnchor),
            providerStack.leadingAnchor.constraint(equalTo: providerScroll.leadingAnchor, constant: 16),
            providerStack.trailingAnchor.constraint(equalTo: providerScroll.trailingAnchor, constant: -16),
            providerStack.heightAnchor.constraint(equalTo: providerScroll.heightAnchor),

            statusLabel.topAnchor.constraint(equalTo: providerScroll.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyContainer.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyContainer.centerYAnchor.constraint(equalTo: tableView.centerYAnchor, constant: -16),
            emptyContainer.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 28),
            emptyContainer.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -28),
        ])
    }

    private func currentCredentials() -> OnlineSubtitleCredentials {
        OnlineSubtitleCredentials.load(from: store.storage, isPrivateSpace: isPrivateSpace)
    }

    private func rebuildProviderChips() {
        for sub in providerStack.arrangedSubviews {
            providerStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        let creds = currentCredentials()
        let configured = Set(creds.configuredProviders)

        let allChip = makeProviderChip(
            title: "全部字幕源",
            isSelected: selectedProviderFilter == nil,
            isConfigured: !configured.isEmpty
        ) { [weak self] in
            guard let self = self else { return }
            MarcoHaptics.selection()
            self.selectedProviderFilter = nil
            self.rebuildProviderChips()
            self.triggerSearch()
        }
        providerStack.addArrangedSubview(allChip)

        for provider in OnlineSubtitleProvider.allCases {
            let isCfg = configured.contains(provider)
            let label = isCfg ? provider.shortLabel : "\(provider.shortLabel)（未配）"
            let chip = makeProviderChip(
                title: label,
                isSelected: selectedProviderFilter == provider,
                isConfigured: isCfg
            ) { [weak self] in
                guard let self = self else { return }
                MarcoHaptics.selection()
                if !isCfg {
                    self.openApiConfig()
                    return
                }
                self.selectedProviderFilter = provider
                self.rebuildProviderChips()
                self.triggerSearch()
            }
            providerStack.addArrangedSubview(chip)
        }
    }

    private func makeProviderChip(
        title: String,
        isSelected: Bool,
        isConfigured: Bool,
        action: @escaping () -> Void
    ) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: isSelected ? .bold : .medium)
        btn.setTitleColor(
            isSelected ? .white : (isConfigured ? MarcoColors.primaryText : MarcoColors.tertiaryText),
            for: .normal
        )
        btn.backgroundColor = isSelected ? MarcoColors.accentTint : MarcoColors.cardSurface
        btn.applyContinuousCorners(14)
        if !isSelected {
            btn.applyHairlineBorder()
        }
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        btn.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return btn
    }

    private func refreshEmptyStateAndSearchIfReady(autoTriggerSearch: Bool) {
        if isPrivateSpace {
            candidates = []
            tableView.reloadData()
            emptyContainer.isHidden = false
            emptyTitleLabel.text = "隐私空间已禁止在线字幕联网"
            emptySubtitleLabel.text = "为保护您的观影隐私，隐私空间中不向第三方字幕站发送剧名请求。您仍可使用「导入本地字幕…」。"
            emptyConfigButton.isHidden = true
            statusLabel.text = "隐私空间安全熔断已生效"
            return
        }

        let creds = currentCredentials()
        if !creds.hasAnyConfigured {
            candidates = []
            tableView.reloadData()
            emptyContainer.isHidden = false
            emptyTitleLabel.text = "尚未配置在线字幕 API"
            emptySubtitleLabel.text = "请先配置射手网 (ASSRT) Token、OpenSubtitles API Key 或自定义字幕接口，保存后将立即自动搜索。"
            emptyConfigButton.isHidden = false
            statusLabel.text = "配置任意字幕站 API 后即可一键搜索与挂载"
            return
        }

        emptyContainer.isHidden = true
        emptyConfigButton.isHidden = true
        if autoTriggerSearch {
            triggerSearch()
        }
    }

    private func triggerSearch() {
        searchTask?.cancel()
        searchGeneration &+= 1
        let expectedGen = searchGeneration
        guard !isPrivateSpace else {
            refreshEmptyStateAndSearchIfReady(autoTriggerSearch: false)
            return
        }
        let creds = currentCredentials()
        guard creds.hasAnyConfigured else {
            refreshEmptyStateAndSearchIfReady(autoTriggerSearch: false)
            return
        }
        let query = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            candidates = []
            lastReports = []
            tableView.reloadData()
            statusLabel.text = "请输入剧名或外文原名后点搜索"
            emptyContainer.isHidden = false
            emptyTitleLabel.text = "输入关键词开始搜索字幕"
            emptySubtitleLabel.text = "支持中文译名、英文原名及集数（如 S01E02）"
            emptyConfigButton.isHidden = true
            return
        }

        isSearching = true
        emptyContainer.isHidden = true
        let epHint = episodeIndex.map { $0 > 0 ? "（优先匹配第 \($0) 集）" : "" } ?? ""
        statusLabel.text = "正在并发检索在线字幕\(epHint)…"
        tableView.reloadData()

        let preferred: [OnlineSubtitleProvider]? = selectedProviderFilter.map { [$0] }
        let service = subtitleService
        let year = videoYear
        let season = seasonNumber
        let ep = episodeIndex

        searchTask = Task { [weak self] in
            do {
                let response = try await service.searchSubtitles(
                    query: query,
                    year: year,
                    seasonNumber: season,
                    episodeIndex: ep,
                    preferredProviders: preferred,
                    credentials: creds,
                    isPrivateSpace: false
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self, self.searchGeneration == expectedGen else { return }
                    self.isSearching = false
                    self.candidates = response.candidates
                    self.lastReports = response.reports
                    self.updateStatusAfterSearch(response: response)
                    self.tableView.reloadData()
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self, self.searchGeneration == expectedGen else { return }
                    self.isSearching = false
                    self.candidates = []
                    self.statusLabel.text = "搜索失败：\(AiService.redactSecret(error.localizedDescription))"
                    self.emptyContainer.isHidden = false
                    self.emptyTitleLabel.text = "在线字幕搜索失败"
                    self.emptySubtitleLabel.text = AiService.redactSecret(error.localizedDescription)
                    self.emptyConfigButton.isHidden = false
                    self.tableView.reloadData()
                }
            }
        }
    }

    private func updateStatusAfterSearch(response: OnlineSubtitleSearchResponse) {
        if response.missingCredentials {
            refreshEmptyStateAndSearchIfReady(autoTriggerSearch: false)
            return
        }
        let errors = response.reports.compactMap { r -> String? in
            guard let msg = r.errorMessage, !msg.isEmpty else { return nil }
            return "\(r.provider.shortLabel)：\(msg)"
        }
        if response.candidates.isEmpty {
            emptyContainer.isHidden = false
            emptyTitleLabel.text = "未找到「\(response.query)」相关字幕"
            emptySubtitleLabel.text = errors.isEmpty
                ? "可尝试改用英文原名、去掉年份/季数，或补充其他字幕站 API。"
                : errors.joined(separator: "\n")
            emptyConfigButton.isHidden = false
            statusLabel.text = "共找到 0 条候选字幕"
        } else {
            emptyContainer.isHidden = true
            let errSuffix = errors.isEmpty ? "" : "（部分源异常：\(errors.joined(separator: "；"))）"
            statusLabel.text = "找到 \(response.candidates.count) 条字幕 · 轻点即可下载并自动挂载\(errSuffix)"
        }
    }

    private func downloadAndApply(_ candidate: OnlineSubtitleCandidate) {
        guard downloadingCandidateId == nil else { return }
        downloadingCandidateId = candidate.id
        statusLabel.text = "正在下载并解包「\(candidate.title)」…"
        tableView.reloadData()

        let creds = currentCredentials()
        let service = subtitleService
        let ep = episodeIndex
        let priv = isPrivateSpace

        downloadTask?.cancel()
        downloadTask = Task { [weak self] in
            do {
                let result = try await service.downloadAndMaterialize(
                    candidate: candidate,
                    credentials: creds,
                    episodeIndex: ep,
                    isPrivateSpace: priv
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self else { return }
                    self.downloadingCandidateId = nil
                    MarcoHaptics.success()
                    self.onSelectSubtitle(result)
                    let dismissCb = self.onDismiss
                    self.dismiss(animated: true) {
                        dismissCb?()
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self else { return }
                    self.downloadingCandidateId = nil
                    MarcoHaptics.error()
                    let safeMsg = AiService.redactSecret(error.localizedDescription)
                    self.statusLabel.text = "挂载失败：\(safeMsg)"
                    self.tableView.reloadData()
                    let alert = UIAlertController(title: "下载字幕失败", message: safeMsg, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好的", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    // MARK: - Actions

    @objc private func handleClose() {
        searchTask?.cancel()
        downloadTask?.cancel()
        let dismissCb = onDismiss
        dismiss(animated: true) {
            dismissCb?()
        }
    }

    @objc private func openApiConfig() {
        MarcoHaptics.selection()
        searchBar.resignFirstResponder()
        MarcoModalPresenter.expandSheetToLarge(for: self)
        let configVC = OnlineSubtitleApiConfigViewController(
            store: store,
            isPrivateSpace: isPrivateSpace,
            subtitleService: subtitleService
        )
        configVC.onCredentialsChanged = { [weak self] in
            guard let self = self else { return }
            if self.navigationController != nil {
                self.needsRefreshOnAppear = true
            } else {
                self.selectedProviderFilter = nil
                self.rebuildProviderChips()
                self.refreshEmptyStateAndSearchIfReady(autoTriggerSearch: true)
            }
        }
        if let nav = navigationController {
            nav.pushViewController(configVC, animated: true)
        } else {
            let options = MarcoModalOptions(
                detents: [.medium, .large],
                preferredFormSheetSize: CGSize(width: 460, height: 540),
                wrapInNavigationController: true
            )
            MarcoModalPresenter.present(configVC, from: self, options: options)
        }
    }

    // MARK: - UISearchBarDelegate

    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        triggerSearch()
    }

    // MARK: - UITableViewDataSource & Delegate

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        candidates.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "sub_candidate")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "sub_candidate")
        let cand = candidates[indexPath.row]
        cell.backgroundColor = MarcoColors.cardSurface
        cell.textLabel?.text = cand.title
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5, weight: .semibold)
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.textLabel?.numberOfLines = 2

        var metaParts: [String] = [cand.provider.shortLabel]
        if !cand.language.isEmpty { metaParts.append(cand.language) }
        if !cand.format.isEmpty { metaParts.append(cand.format.uppercased()) }
        if cand.downloadCount > 0 { metaParts.append("↓\(cand.downloadCount)") }
        cell.detailTextLabel?.text = metaParts.joined(separator: " · ")
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText

        if downloadingCandidateId == cand.id {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            cell.accessoryView = spinner
            cell.accessoryType = .none
        } else {
            cell.accessoryView = nil
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < candidates.count else { return }
        MarcoHaptics.selection()
        downloadAndApply(candidates[indexPath.row])
    }
}
