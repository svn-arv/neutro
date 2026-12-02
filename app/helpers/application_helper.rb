module ApplicationHelper
  # Apex pages render without org; chrome asks before naming one.
  def in_org_context?
    respond_to?(:current_account) && current_account.present?
  end

  def current_org_name
    current_account.name if in_org_context?
  end

  def switchable_accounts
    return Account.none unless in_org_context? && user_signed_in?

    current_user.accounts.where.not(id: current_account.id).order(:name)
  end

  # Citation outlives document; sources snapshot holds no timestamp. Resolve once per render.
  def live_document_content_dates(sources)
    Document.where(id: sources.map { |source| source["document_id"] }.uniq)
            .pluck(:id, :content_updated_at).to_h
  end

  def nav_link_to(label, path)
    active = current_page?(path)
    link_to label, path,
            class: class_names("rounded-md px-2.5 py-1.5 text-[13px] font-medium no-underline transition",
                               "bg-accent-soft text-accent" => active,
                               "text-muted hover:text-ink" => !active),
            aria: { current: ("page" if active) }
  end
end
