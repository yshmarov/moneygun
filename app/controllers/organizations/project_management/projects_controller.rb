# frozen_string_literal: true

class Organizations::ProjectManagement::ProjectsController < Organizations::ProjectManagement::BaseController
  allow_api_access :index, scope: "projects:read"
  allow_api_access :show, scope: "projects:read"
  allow_api_access :create, scope: "projects:write", via: :post
  allow_api_access :update, scope: "projects:write", via: :patch
  allow_api_access :destroy, scope: "projects:write", via: :delete
  wrap_parameters false

  # The scalar fields a token may write: nothing that is a file, a secret, money or contact data.
  API_FIELDS = {
    "name" => [String], "description" => [String], "status" => [String], "priority" => [String], "category" => [String],
    "is_active" => [TrueClass, FalseClass], "start_date" => [String], "due_date" => [String],
    "completion_percentage" => [Integer], "tags" => [Array]
  }.freeze

  before_action :set_project, only: %i[show edit update destroy]

  # GET /organizations/1/project_management/projects
  def index
    authorize_api ProjectManagement::Project
    return render_api_index if Current.access_token

    @projects = @organization.project_management_projects
  end

  # GET /organizations/1/project_management/projects/1
  def show
    return unless Current.access_token

    audit_metadata_read(@project)
    render json: ProjectManagement::ProjectRepresentation.call(@project, urls: self)
  end

  # GET /organizations/1/project_management/projects/new
  def new
    @project = @organization.project_management_projects.new
    authorize @project
  end

  # GET /organizations/1/project_management/projects/1/edit
  def edit; end

  # POST /organizations/1/project_management/projects
  def create
    @project = @organization.project_management_projects.new(project_params.merge(membership: Current.membership))
    authorize_api @project

    if @project.save
      log_project_event("project_management.project.created", subject: @project)
      return render json: ProjectManagement::ProjectRepresentation.call(@project, urls: self), status: :created, location: organization_project_management_project_url(@organization, @project) if Current.access_token

      respond_to do |format|
        flash[:notice] = t(".success")
        format.html { redirect_to organization_project_management_project_url(@organization, @project) }
        format.turbo_stream { render turbo_stream: turbo_stream.visit(organization_project_management_project_url(@organization, @project)) }
      end
    elsif Current.access_token
      api_validation_failed(@project)
    else
      render :new, status: :unprocessable_content
    end
  end

  # PATCH/PUT /organizations/1/project_management/projects/1
  def update
    if @project.update(project_params)
      log_project_event("project_management.project.updated", subject: @project, changes: @project.previous_changes.except("updated_at"))
      return render json: ProjectManagement::ProjectRepresentation.call(@project, urls: self) if Current.access_token

      respond_to do |format|
        flash[:notice] = t(".success")
        format.html { redirect_to organization_project_management_project_url(@organization, @project) }
        format.turbo_stream { render turbo_stream: turbo_stream.visit(organization_project_management_project_url(@organization, @project)) }
      end
    elsif Current.access_token
      api_validation_failed(@project)
    else
      render :edit, status: :unprocessable_content
    end
  end

  # DELETE /organizations/1/project_management/projects/1
  def destroy
    metadata = { project_id: @project.id, project_name: @project.name }
    @project.destroy!
    log_project_event("project_management.project.deleted", **metadata)
    return head :no_content if Current.access_token

    redirect_to organization_project_management_projects_url(@organization), notice: t(".success")
  end

  private

  def set_project
    @project = @organization.project_management_projects.find(params.expect(:id))
    authorize_api @project
  end

  def render_api_index
    raise Integrations::InvalidRequest unless request.query_parameters.except("cursor", "limit", "format").empty?

    collection = Integrations::Collection.new(@organization.project_management_projects.includes(:organization), params, context: "projects:#{Current.access_token.reference}:#{@organization.to_param}")
    records = collection.records
    audit_metadata_read(records)
    next_url = organization_project_management_projects_url(@organization, cursor: collection.next_cursor, limit: params[:limit], format: :json)
    render_api_list(records.map { ProjectManagement::ProjectRepresentation.call(it, urls: self) }, collection:, next_url:)
  end

  def project_params
    return api_project_params if Current.access_token

    permitted = params.expect(project: [:name, :description, :status, :priority, :start_date, :due_date,
                                        :scheduled_at, :budget, :is_active, :category, :document, :body,
                                        :contact_email, :website_url, :phone_number, :start_time,
                                        :completion_percentage, :color, :search_keywords, :secret_token,
                                        :price, :cost, :cover_image,
                                        { tags: [], attachments: [], gallery: [] }])
    uploads_only(permitted, @project, :document, :cover_image, :attachments, :gallery)
  end

  def api_project_params
    attributes = api_body("project", API_FIELDS)
    %w[start_date due_date].each { |field| api_date(attributes[field]) if attributes.key?(field) }
    attributes
  end

  def api_date(value)
    Date.iso8601(value) if value
  rescue Date::Error
    raise Integrations::InvalidRequest
  end

  def log_project_event(action, subject: nil, **metadata)
    AuditLog.log!(organization: @organization, actor: Current.audit_actor, subject: subject,
                  action: action, actor_kind: Current.audit_actor_kind, mini_app: "project_management", metadata: metadata)
  end
end
