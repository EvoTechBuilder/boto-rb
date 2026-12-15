# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateEndpointTest < Minitest::Test
  include GenerateCommandHelpers

  def test_endpoint_id_is_a_uuid_when_the_resource_has_a_model_and_the_project_uses_uuid_ids
    use_botofile(UUID_BOTOFILE)
    generate(%w[model catalogo product --skip-tests --skip-repository --skip-migration])
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  param :id, Boto::Uuid\n"
  end

  def test_endpoint_id_stays_an_integer_without_a_model
    use_botofile(UUID_BOTOFILE)
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  param :id, Integer\n"
  end

  def test_endpoint_writes_the_route_with_its_typed_path_param_and_schema
    generate(%w[schema catalogo product --skip-tests])
    generate(%w[endpoint catalogo products/show get /products/:id id:integer --returns product])

    assert_equal <<~RUBY, read(ENDPOINT_PATH)
      # frozen_string_literal: true

      class Catalogo::Products::Show < Boto::Endpoint
        get "/products/:id"
        param :id, Integer
        returns Catalogo::ProductSchema

        def call(id:)
          raise NotImplementedError, "Catalogo::Products::Show#call"
        end
      end
    RUBY
  end

  def test_endpoint_path_param_defaults_to_integer_for_id_and_foreign_keys
    generate(%w[endpoint catalogo shops/products/show get /shops/:shop_id/products/:id])

    source = read("apps/catalogo/src/endpoints/shops/products/show.rb")
    assert_includes source, %(  param :shop_id, Integer\n)
    assert_includes source, %(  param :id, Integer\n)
  end

  def test_endpoint_path_param_defaults_to_string_otherwise
    generate(%w[endpoint catalogo products/show get /products/:slug])

    assert_includes read(ENDPOINT_PATH), %(  param :slug, String\n)
  end

  def test_endpoint_path_param_type_given_on_the_command_wins
    generate(%w[endpoint catalogo products/show get /products/:id id:string])

    assert_includes read(ENDPOINT_PATH), %(  param :id, String\n)
  end

  def test_endpoint_with_body_and_list_response
    generate(%w[schema catalogo product --skip-tests])
    generate(%w[schema catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/create post /products --body create_product --returns [product]])

    assert_equal <<~RUBY, read(CREATE_ENDPOINT_PATH)
      # frozen_string_literal: true

      class Catalogo::Products::Create < Boto::Endpoint
        post "/products"
        body Catalogo::CreateProductSchema
        returns [Catalogo::ProductSchema]

        def call(body:)
          raise NotImplementedError, "Catalogo::Products::Create#call"
        end
      end
    RUBY
  end

  def test_endpoint_without_params_or_schemas_has_a_bare_call
    generate(%w[endpoint catalogo ping get /ping])

    assert_equal <<~RUBY, read("apps/catalogo/src/endpoints/ping.rb")
      # frozen_string_literal: true

      class Catalogo::Ping < Boto::Endpoint
        get "/ping"

        def call
          raise NotImplementedError, "Catalogo::Ping#call"
        end
      end
    RUBY
  end

  def test_endpoint_test_sends_the_bearer_token_when_auth_is_enabled
    generate(%w[endpoint catalogo products/show get /products/:id id:integer])

    assert_equal <<~RUBY, read(ENDPOINT_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::Products::ShowTest < Minitest::Test
        def test_get_products_id
          response = Rack::MockRequest.new(APP).get(
            "/products/1",
            "HTTP_AUTHORIZATION" => "Bearer test-token"
          )
          flunk "assert the response of GET /products/:id (status \#{response.status})"
        end
      end
    RUBY
  end

  def test_endpoint_test_has_no_token_without_the_auth_plugin
    File.write(File.join(@dir, "apps/catalogo/config/plugins.rb"), "Boto::Plugin.configure do |plugin|\nend\n")

    generate(%w[endpoint catalogo ping get /ping])

    assert_includes read("apps/catalogo/test/endpoints/ping_test.rb"),
                    %(response = Rack::MockRequest.new(APP).get("/ping")\n)
  end

  def test_endpoint_test_sends_input_for_writing_and_query_verbs
    generate(%w[schema catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/create post /products --body create_product])
    generate(%w[endpoint catalogo products/search query /products/search])

    assert_includes read(CREATE_ENDPOINT_TEST_PATH), <<~CALL
      Rack::MockRequest.new(APP).post(
            "/products",
            input: "{}",
            "CONTENT_TYPE" => "application/json",
            "HTTP_AUTHORIZATION" => "Bearer test-token"
          )
    CALL
    assert_includes read(SEARCH_ENDPOINT_TEST_PATH), <<~CALL
      Rack::MockRequest.new(APP).request(
            "QUERY",
            "/products/search",
            input: "{}",
            "HTTP_AUTHORIZATION" => "Bearer test-token"
          )
    CALL
  end

  def test_endpoint_refuses_an_unknown_body_schema_before_writing
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/create post /products --body prodcut]) }

    assert_equal %(unknown schema "prodcut" for --body (no src/schemas/prodcut_schema.rb in catalogo)), error.message
    refute_path_exists File.join(@dir, CREATE_ENDPOINT_PATH)
    assert_empty @out.string
  end

  def test_endpoint_refuses_an_unknown_list_schema_for_returns_before_writing
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id --returns [prodcut]]) }

    assert_equal %(unknown schema "prodcut" for --returns (no src/schemas/prodcut_schema.rb in catalogo)), error.message
    refute_path_exists File.join(@dir, ENDPOINT_PATH)
    assert_empty @out.string
  end

  def test_body_and_returns_are_refused_outside_endpoints
    schema_error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product --body create_product]) }
    operation_error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product --returns product]) }

    assert_equal "--body and --returns only apply to endpoint", schema_error.message
    assert_equal "--body and --returns only apply to endpoint", operation_error.message
    refute_path_exists File.join(@dir, SCHEMA_PATH)
    refute_path_exists File.join(@dir, OPERATION_PATH)
  end

  def test_endpoint_refuses_an_unknown_verb
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show GET /products/:id]) }

    assert_equal %(unknown verb "GET" (available: get, post, put, patch, delete, query)), error.message
  end

  def test_endpoint_refuses_a_path_without_a_leading_slash
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get products/:id]) }

    assert_equal %(invalid path "products/:id" (start with / and use letters, digits, _ - / : .)), error.message
  end

  def test_endpoint_refuses_a_field_that_is_not_a_path_param
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id price:float]) }

    assert_equal %(field "price" is not a path param of /products/:id), error.message
  end

  def test_endpoint_refuses_a_non_scalar_path_param
    generate(%w[schema catalogo product --skip-tests])
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id id:product]) }

    assert_equal %(path param "id" must be a scalar type (string, text, integer, bigint, float, decimal, boolean, date, time, local_time, json, uuid)),
                 error.message
  end

  def test_endpoint_is_refused_for_a_library
    add_library("dominio")

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint dominio products/show get /products/:id]) }

    assert_equal "endpoints are only generated for HTTP projects (dominio uses :library)", error.message
  end

  def test_endpoint_is_refused_for_a_non_http_gem_template
    template_gem = FakeTemplateGem.new
    template_gem.write_file("batch", ".keep", "")
    template_gem.declare("batch", http: false)
    template_gem.activate
    Boto::CLI::Commands::Add.new(%w[batch jobs], cwd: @dir, out: @out, err: @err).call

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint jobs products/show get /products/:id]) }

    assert_equal "endpoints are only generated for HTTP projects (jobs uses :batch)", error.message
  ensure
    template_gem&.cleanup
  end
end
