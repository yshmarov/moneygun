# frozen_string_literal: true

# A cursor-paginated list: oldest first, signed cursors bound to one context
# (token, resource, organization, filters), with an upper bound captured on the
# first page so a traversal does not chase records created after it started.
class Integrations::Collection
  attr_reader :next_cursor

  def initialize(scope, params, context:)
    @scope = scope
    @params = params
    @context = context
  end

  def records
    limit = Integer(@params.fetch(:limit, 50).to_s, 10, exception: false)
    raise Integrations::InvalidRequest unless limit&.between?(1, 100)

    verifier = Rails.application.message_verifier("integration-pagination")
    if @params[:cursor].present?
      cursor = verifier.verify(@params[:cursor], purpose: @context)
      @scope = @scope.where("#{@scope.table_name}.id > ?", @scope.klass.decode_id(cursor.fetch("after")))
      upper = @scope.klass.decode_id(cursor.fetch("upper"))
    else
      upper = @scope.maximum(:id) || 0
    end
    records = @scope.where(id: ..upper).reorder(id: :asc).limit(limit + 1).to_a
    if records.size > limit
      records.pop
      @next_cursor = verifier.generate({ "after" => @scope.klass.encode_id(records.last.id), "upper" => @scope.klass.encode_id(upper) }, purpose: @context, expires_in: 1.hour)
    end
    records
  end
end
