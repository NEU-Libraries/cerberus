# frozen_string_literal: true

module MyDrsHelper
  # The header's name: a link to the person's My DRS, or plain text for someone
  # who has none, so the name never leads to a dead end. See
  # docs/people-and-routing.md.
  def my_drs_name(name, link_class:, text_class:)
    my_drs? ? link_to(name, my_drs_path, class: link_class) : tag.span(name, class: text_class)
  end

  # MyDrsController turns away anyone without a NUID, and the header's menu
  # offers My DRS only to someone who is not a guest.
  def my_drs?
    effective_user.present? && effective_user.messageable? && effective_user.nuid.present?
  end
end
