# frozen_string_literal: true

require 'rails_helper'

# GhostNode fork: the backfill settings appear in admin -> Server settings -> Discovery.
RSpec.describe 'admin/settings/discovery/show', type: :view do
  before do
    stub_template 'admin/settings/shared/_links.html.haml' => ''
    assign(:admin_settings, Form::AdminSettings.new)
    allow(view).to receive(:admin_settings_discovery_path).and_return('/admin/settings/discovery')
  end

  it 'renders both fields with their labels' do
    render

    expect(rendered).to include('ghostnode_backfill_enabled', 'ghostnode_backfill_limit', I18n.t('simple_form.labels.form_admin_settings.ghostnode_backfill_limit'))
  end
end
