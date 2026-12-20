# frozen_string_literal: true

class WebhookService < BaseService
  def call(event, object)
    @event  = Webhooks::EventPresenter.new(event, object)
    @body   = serialize_event

    webhooks_for_event.each do |webhook_id|
      Webhooks::DeliveryWorker.perform_async(webhook_id, @body)
    end
  end

  private

  def webhooks_for_event
    Webhook.enabled.where('? = ANY(events)', @event.type).pluck(:id)
  end

  def serialize_event
    Ghostnode::AdultView.closed do # GHOSTNODE (R5b): webhook receivers are not checked - marked posts (e.g. in a report) stay out
      ActiveModelSerializers::SerializableResource
        .new(@event, serializer: REST::Admin::WebhookEventSerializer, scope: nil, scope_name: :current_user)
        .to_json
    end
  end
end
