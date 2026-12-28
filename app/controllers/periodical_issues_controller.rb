# One issue of a magazine: its printings, and correcting what was read from
# ISFDB's notes. A correction stays through the nightly sync.
class PeriodicalIssuesController < ApplicationController
  before_action :set_issue

  FIELDS = %w[number label].freeze

  def edit; end

  def update
    changes = params.expect(issue: FIELDS).to_h.transform_values { |v| v.strip.presence }.reject { |field, value| @issue[field] == value }
    changes["number"] = Periodicals::IssueNumber.tidy(changes["number"]) if changes["number"]
    if changes.any?
      @issue.update!(changes.merge(field_sources: @issue.field_sources.merge(changes.keys.index_with { "manual" })))
      Periodicals::Filing.refresh(@issue) if @issue.work
    end
    redirect_to periodical_path(@periodical, anchor: helpers.dom_id(@issue)), notice: ("#{@issue.name} corrected." if changes.any?)
  end

  private

  def set_issue
    @periodical = Periodical.find_by!(slug: params[:periodical_id])
    @issue = @periodical.issues.find(params[:id])
  end
end
