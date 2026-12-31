# frozen_string_literal: true

require "application_system_test_case"

class MobileAccessibilitySystemTest < ApplicationSystemTestCase
  WCAG = { type: "tag", values: %w[wcag2a wcag2aa wcag21a wcag21aa wcag22a wcag22aa] }.freeze

  setup do
    @organization = organizations(:one)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [
                                      { name: "prefers-color-scheme", value: "light" },
                                      { name: "prefers-reduced-motion", value: "reduce" }
                                    ])
    sign_in users(:one)
  end

  teardown do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  test "pages stay axe clean and do not scroll sideways on a phone" do
    viewport(390)

    [organization_dashboard_path(@organization), organization_path(@organization), organization_memberships_path(@organization), user_path].each do |path|
      visit path

      assert_selector "main#main-content"
      assert_axe_clean
      assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"), "#{path} scrolls sideways at 390px"
    end
  end

  test "mobile filters stay visible and apply their selection" do
    [320, 768].each do |width|
      viewport(width)
      visit organization_memberships_path(@organization)
      menu = find("[data-controller~='filter-menu']")
      menu.find("[data-dropdown-target='trigger']").click
      panel = menu.find("[data-dropdown-target='menu']")

      assert_in_viewport panel
      panel.find("[data-filter-menu-target='master']").uncheck
      panel.find("input[value='admin']").check
      panel.find("button[type='submit']").click

      assert_selector "[data-controller~='filter-menu'] [data-dropdown-target='trigger'] .badge", text: "1"
      assert_includes page.current_url, "admin"
      assert_selector "input[value='admin']:checked", visible: :all

      find("[data-controller~='filter-menu'] [data-dropdown-target='trigger']").click
      find("[popover] input[value='admin']").send_keys(:escape)

      assert_no_selector "[popover] input[value='admin']"
      assert page.evaluate_script("document.activeElement.dataset.dropdownTarget == 'trigger'")
    end
  end

  test "organization and language menus fit at 320 pixels with enlarged text" do
    other = organizations(:two)
    other.memberships.create!(user: users(:one), role: :member)
    viewport(320)

    [organization_dashboard_path(@organization), user_path].each do |path|
      visit path
      page.execute_script("document.documentElement.style.fontSize = '200%'")
      trigger = find("main [data-dropdown-target='trigger']")
      trigger.click

      panel = find("main [data-dropdown-target='menu']:popover-open")

      assert panel.has_link?(other.name) if path == organization_dashboard_path(@organization)

      assert_in_viewport panel
      panel.find("a", match: :first).send_keys(:escape)

      assert_no_selector "main [data-dropdown-target='menu']:popover-open"
      assert trigger.evaluate_script("this === document.activeElement")
    end
  end

  test "profile controls survive narrow screens and increased text spacing" do
    viewport(320)
    visit user_path
    page.execute_script(<<~JS)
      const style = document.createElement('style')
      style.textContent = '* {line-height:1.5 !important;letter-spacing:0.12em !important;word-spacing:0.16em !important} p {margin-bottom:2em !important}'
      document.head.append(style)
    JS

    all("main [role='switch']").each { |control| assert_in_viewport control }
    [find("a[href='#{new_user_email_change_path}']"), *all("[data-theme-target='option']")].each do |control|
      bounds = control.evaluate_script("({width:this.getBoundingClientRect().width,height:this.getBoundingClientRect().height})")

      assert_operator bounds["width"], :>=, 44
      assert_operator bounds["height"], :>=, 44
      assert_in_viewport control
    end
    assert_axe_clean(runOnly: WCAG)

    viewport(768)
    visit user_path
    page.execute_script("document.documentElement.style.fontSize = '200%'")

    last_action = all("main a, main button").last
    last_action.execute_script("this.scrollIntoView({block: 'end'}); this.focus()")
    bottom = last_action.evaluate_script("this.getBoundingClientRect().bottom")
    dock_top = find("nav.dock").evaluate_script("this.getBoundingClientRect().top")

    assert_operator bottom.floor, :<=, dock_top.ceil
  end

  test "appearance choices remain selected after a reload" do
    viewport(390)
    visit user_path

    { "dark" => "linear-dark", "light" => "linear-light", "system" => "linear-light" }.each do |scheme, theme|
      find("button[data-theme-scheme-param='#{scheme}']").click

      assert_selector "html[data-theme='#{theme}']"
      assert_selector "button[data-theme-scheme-param='#{scheme}'][aria-pressed='true']"
      assert_selector "[data-theme-target='option'][aria-pressed='false']", count: 2

      page.refresh

      assert_selector "html[data-theme='#{theme}']"
      assert_selector "button[data-theme-scheme-param='#{scheme}'][aria-pressed='true']"
    end
  end

  test "a temporary confirmation leaves the form and mobile navigation unobstructed" do
    viewport(390)
    visit edit_organization_path(@organization)
    fill_in "organization_name", with: "Example Studio"
    click_on I18n.t("shared.actions.save_changes")

    message = I18n.t("organizations.update.success")
    toast = find("[role=status]", text: message)
    toast.find("button").execute_script("this.focus()")
    navigation = find("nav[aria-label='#{I18n.t('shared.aria.mobile_navigation')}']")

    assert_operator find("main").evaluate_script("this.getBoundingClientRect().bottom"), :<=,
                    toast.evaluate_script("this.getBoundingClientRect().top")
    assert_operator toast.evaluate_script("this.getBoundingClientRect().bottom"), :<=,
                    navigation.evaluate_script("this.getBoundingClientRect().top")

    find_field("organization_name").execute_script("this.focus()")

    assert_no_selector "[role=status]", text: message, wait: 7
    assert_field "organization_name", with: "Example Studio"
  end

  test "an inline confirmation gives way to the next submission result" do
    viewport(320)
    visit new_sudo_path
    click_on I18n.t("users.sudo.new.resend")
    message = I18n.t("users.sudo.resent")
    notice = find("main [role=status]", text: message)

    assert_operator notice.evaluate_script("this.getBoundingClientRect().top"), :>=,
                    find("header").evaluate_script("this.getBoundingClientRect().bottom")

    wrong_code = users(:one).magic_links.for_sudo.order(:created_at).last.code.tr("0-9", "1-90")
    fill_in "code", with: wrong_code
    click_on I18n.t("users.sudo.new.submit")

    assert_selector "main [role=alert]", text: I18n.t("users.sudo.invalid_code")
    assert_no_selector "main [role=status]", text: message
  end

  private

  def viewport(width)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true)
  end

  def assert_in_viewport(element)
    wait_for_turbo
    # Floating UI positions the popover on the next frame.
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[arguments.length - 1]))")
    bounds = element.evaluate_script("({left:this.getBoundingClientRect().left,right:this.getBoundingClientRect().right,width:document.documentElement.clientWidth})")

    assert_operator bounds["left"], :>=, 0
    assert_operator bounds["right"], :<=, bounds["width"]
  end
end
