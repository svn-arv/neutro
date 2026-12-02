class AsksController < ApplicationController
  include TenantScoped

  def show
    @conversation = conversations.find(params[:id]) if params[:id]
    @messages = @conversation ? ChatMessage.thread_for(conversation: @conversation).includes(:query).to_a : []
    # Use the same methods as broadcast to keep streamed and reloaded pages consistent.
    @pending = @conversation&.answering? || false
    @sources = @conversation&.latest_sources || []
    @conversations = conversations.to_a
  end

  def create
    question = params[:q].to_s.strip
    conversation = params[:conversation_id].present? ? conversations.find(params[:conversation_id]) : nil
    return redirect_to conversation ? conversation_path(conversation) : ask_path if question.blank?

    conversation ||= Conversation.draft(account: current_account, user: current_user, question: question)
    choose_model(conversation)
    answer = Actions::RecordQuestion.call(conversation: conversation, question: question)
    redirect_to conversation_path(answer.conversation)
  rescue ActiveRecord::RecordNotUnique
    # Second question raced the first; partial unique index on pending answers.
    redirect_to conversation_path(conversation), alert: "Still working on the last question."
  end

  # Stopping is a decision about the answer, so it is recorded rather than left
  # to the browser dropping a request. The job checks this before it writes.
  def stop
    conversation = conversations.find(params[:id])
    conversation.chat_messages.find_by(role: :answer, status: :pending)&.update!(status: :stopped)
    redirect_to conversation_path(conversation)
  end

  def destroy
    conversations.find(params[:id]).destroy!
    redirect_to ask_path
  end

  RATINGS = { "helpful" => true, "unhelpful" => false }.freeze

  # Asker rating is only way to mark a covered answer as a gap. Tampered forms
  # (values outside RATINGS) are silently ignored.
  def rate
    answer = ChatMessage.where(conversation: conversations, role: :answer, status: :answered).find(params[:id])
    rating = RATINGS[params[:rating]]
    answer.query&.update!(helpful: rating) unless rating.nil?
    redirect_to conversation_path(answer.conversation)
  end

  private

  # Tampered model choices are ignored. Draft saved on first message; existing
  # conversations skip autosave (writes new records, not changed ones).
  def choose_model(conversation)
    chosen = params[:generation_model]
    return unless chosen.present? && current_account.may_use_generation_model?(chosen)

    conversation.generation_model = chosen
    conversation.save! if conversation.persisted?
  end

  # Tenant-scoped: conversations are personal to user within organization.
  def conversations
    Conversation.owned_by(account: current_account, user: current_user)
  end
end
