#!/bin/sh
# Replay dos capitulos 1 a 6 (rodada 2). Requer env.sh e rec.sh em $WORK.
WORK=${WORK:?set WORK to an empty folder}
BOTO_REPO=${BOTO_REPO:?set BOTO_REPO to the boto checkout}
. "$WORK/env.sh"; . "$WORK/rec.sh"
BOTO="ruby -I$BOTO_REPO/gems/boto-rb-cli/lib $BOTO_REPO/gems/boto-rb-cli/exe/boto"
SNAP() { # snap NN: copia a solution (sem banco, log, bundle) para comparar capitulos
  rm -rf "$WORK/snap-$1"; mkdir -p "$WORK/snap-$1"
  tar -C "$WORK/store" --exclude='*.sqlite3*' --exclude='./log' --exclude='./.bundle' --exclude='./tmp' -cf - . | tar -C "$WORK/snap-$1" -xf -
}
c() { printf '$ %s\n' "$1" >> "$LOG"; timeout 60 sh -c "$1" >> "$LOG" 2>&1; echo "" >> "$LOG"; echo "# exit $?" >> "$LOG"; echo >> "$LOG"; }

rm -rf "$WORK/store" "$WORK/refs-attempt" "$WORK"/snap-* "$WORK/logs"; mkdir -p "$WORK/logs"
cd "$WORK"

# ---------- capitulo 1
LOG=$WORK/logs/01-installation.txt; : > "$LOG"
rec "$LOG" 'ruby -v'; rec "$LOG" 'gem list boto-rb-cli'; rec "$LOG" 'boto --version'; rec "$LOG" 'boto help'
# ---------- capitulo 2
LOG=$WORK/logs/02-create-the-solution.txt; : > "$LOG"
rec "$LOG" "$BOTO help new"
rec "$LOG" "$BOTO new store"
cd "$WORK/store"
rec "$LOG" 'cat Botofile'
rec "$LOG" 'bin/setup'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'ls -la'
SNAP 02
# ---------- capitulo 3
cd "$WORK/store"
LOG=$WORK/logs/03-first-api.txt; : > "$LOG"
rec "$LOG" 'bin/boto help add'
rec "$LOG" 'bin/boto add webapi sales'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'cat Botofile'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'cat apps/sales/config/plugins.rb'
rec "$LOG" 'cat apps/sales/config/database.yml'
rec "$LOG" 'bin/dev --help'
bin/dev > "$WORK/logs/dev-ch3.log" 2>&1 &
PID=$!
printf '$ bin/dev &   # servidor em segundo plano, so pelo tempo dos curl\n' >> "$LOG"
c 'curl -s -i --retry 30 --retry-connrefused --retry-delay 1 http://127.0.0.1:3000/health/live'
c 'curl -s http://127.0.0.1:3000/openapi.json'
c 'curl -s -i http://127.0.0.1:3000/'
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
printf '# saida do bin/dev (stdout e stderr):\n' >> "$LOG"; cat "$WORK/logs/dev-ch3.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
SNAP 03
# ---------- capitulo 4
cd "$WORK/store"
LOG=$WORK/logs/04-models-and-database.txt; : > "$LOG"
rec "$LOG" 'bin/boto add library catalog'
rec "$LOG" 'bin/boto g model catalog product "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'bin/boto ref sales catalog'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'bin/boto g repository sales product --model catalog/product'
rec "$LOG" 'bin/boto g migration sales create_products "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'bin/boto db status'
rec "$LOG" 'bin/boto db migrate'
rec "$LOG" 'bin/boto db status'
rec "$LOG" 'cat libs/catalog/models/product.rb'
rec "$LOG" 'cat apps/sales/repositories/product_repository.rb'
rec "$LOG" 'cat apps/sales/db/migrations/*_create_products.rb'
rec "$LOG" 'bin/boto g model sales order "product:references" "quantity:integer"'
rec "$LOG" 'cat apps/sales/models/order.rb'
rec "$LOG" 'cat apps/sales/db/migrations/*_create_orders.rb'
rec "$LOG" 'bin/boto db migrate'
rec "$LOG" 'bin/boto db status'
rec "$LOG" 'bin/boto check'
rec "$LOG" 'bin/boto test sales'
printf '\n# passo manual: os testes gerados tem flunk; escrevo o corpo de cada um (fica igual ao arquivo do capitulo)\n' >> "$LOG"
cat > apps/sales/test/repositories/product_repository_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::ProductRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::ProductRepository.find!(product.id).name
    end
  end
end
EOF
cat > apps/sales/test/repositories/order_repository_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::OrderRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::OrderRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      order = Sales::OrderRepository.create(product_id: product.id, quantity: 2)

      assert_equal 2, Sales::OrderRepository.find!(order.id).quantity
    end
  end
end
EOF
rec "$LOG" 'cat apps/sales/test/repositories/product_repository_test.rb'
rec "$LOG" 'cat apps/sales/test/repositories/order_repository_test.rb'
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto test catalog'
printf '\n# isolamento na pratica: uma violacao temporaria na library\n' >> "$LOG"
rec "$LOG" 'printf "%s\n" "# frozen_string_literal: true" "" "class Catalog::Leak" "  REPO = Sales::ProductRepository" "end" > libs/catalog/models/leak.rb && cat libs/catalog/models/leak.rb'
rec "$LOG" 'bin/boto check'
rec "$LOG" 'rm libs/catalog/models/leak.rb'
rec "$LOG" 'bin/boto check'
SNAP 04
# ---------- capitulo 5
cd "$WORK/store"
LOG=$WORK/logs/05-endpoints-and-schemas.txt; : > "$LOG"
rec "$LOG" 'bin/boto help generate'
rec "$LOG" 'bin/boto g endpoint sales products index'
rec "$LOG" 'bin/boto g endpoint sales products/index'
rec "$LOG" 'bin/boto g endpoint sales products/show'
rec "$LOG" 'bin/boto g endpoint sales products/create'
rec "$LOG" 'cat apps/sales/endpoints/products/index.rb'
rec "$LOG" 'cat apps/sales/endpoints/products/create.rb'
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto g schema sales product_input "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'bin/boto g schema sales product "id:integer" "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'cat apps/sales/schemas/product_input_schema.rb'
rec "$LOG" 'cat apps/sales/schemas/product_schema.rb'
rec "$LOG" 'bin/boto g endpoint sales products/index --force'
rec "$LOG" 'bin/boto g endpoint sales products/show --force'
rec "$LOG" 'bin/boto g endpoint sales products/create --force'
rec "$LOG" 'cat apps/sales/endpoints/products/create.rb'
printf '\n# passo manual: o corpo de cada endpoint (o gerador deixa NotImplementedError)\n' >> "$LOG"
cat > apps/sales/endpoints/products/index.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
EOF
cat > apps/sales/endpoints/products/show.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    Sales::ProductRepository.find(id) or not_found
  end
end
EOF
cat > apps/sales/endpoints/products/create.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    Sales::ProductRepository.create(**body.to_h)
  end
end
EOF
rec "$LOG" 'cat apps/sales/endpoints/products/show.rb'
rec "$LOG" 'cat apps/sales/endpoints/products/create.rb'
rec "$LOG" 'cat apps/sales/endpoints/products/index.rb'
rec "$LOG" 'cat apps/sales/config/environments/development/plugins.rb'
bin/dev > "$WORK/logs/dev-ch5.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/dev), so pelo tempo dos curl; o token de development e dev-token\n$ bin/dev &\n' >> "$LOG"
AUTH='-H "Authorization: Bearer dev-token"'
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 $AUTH 127.0.0.1:3000/products"
c "curl -s -i -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"name\":\"Caneca\",\"price\":\"19.90\"}' 127.0.0.1:3000/products"
c "curl -s -i -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"name\":\"Camiseta\",\"price\":\"49.90\"}' 127.0.0.1:3000/products"
c "curl -s -i $AUTH 127.0.0.1:3000/products"
c "curl -s -i $AUTH 127.0.0.1:3000/products/1"
c "curl -s -i $AUTH 127.0.0.1:3000/products/99"
c "curl -s -i -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"price\":\"abc\"}' 127.0.0.1:3000/products"
c "curl -s -i $AUTH 127.0.0.1:3000/products/abc"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
printf '# saida do bin/dev:\n' >> "$LOG"; cat "$WORK/logs/dev-ch5.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
printf '\n# passo manual: os testes de endpoint gerados tem flunk; escrevo o corpo de cada um, com os status que o curl mostrou\n' >> "$LOG"
cat > apps/sales/test/endpoints/products/index_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.transaction(rollback: :always) do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_includes JSON.parse(response.body).map { _1["name"] }, "Caneca"
    end
  end
end
EOF
cat > apps/sales/test/endpoints/products/show_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowTest < Minitest::Test
  def test_get_products_id
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products/#{product.id}", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Caneca", JSON.parse(response.body)["name"]
    end
  end

  def test_get_missing_product_is_404
    response = Rack::MockRequest.new(APP).get("/products/999999", "HTTP_AUTHORIZATION" => "Bearer test-token")

    assert_equal 404, response.status
  end
end
EOF
cat > apps/sales/test/endpoints/products/create_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::CreateTest < Minitest::Test
  def test_post_products
    Sales::ProductRepository.transaction(rollback: :always) do
      input = %({"name":"Camiseta","price":"49.90"})

      response = Rack::MockRequest.new(APP).post("/products", input:, "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Camiseta", JSON.parse(response.body)["name"]
    end
  end

  def test_post_invalid_product_is_422
    response = Rack::MockRequest.new(APP).post("/products", input: %({"price":"abc"}), "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => "Bearer test-token")

    assert_equal 422, response.status
  end
end
EOF
printf '\n# passo manual: os testes de schema gerados tambem tem flunk\n' >> "$LOG"
cat > apps/sales/test/schemas/product_input_schema_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::ProductInputSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    input = Sales::ProductInputSchema.coerce("name" => "Caneca", "price" => "19.90")

    assert_equal "Caneca", input.name
    assert_equal BigDecimal("19.90"), input.price
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductInputSchema.coerce("price" => "abc") }
  end
end
EOF
cat > apps/sales/test/schemas/product_schema_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::ProductSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    product = Sales::ProductSchema.coerce("id" => 1, "name" => "Caneca", "price" => "19.90")

    assert_equal 1, product.id
    assert_equal "Caneca", product.name
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductSchema.coerce("id" => "abc", "name" => "Caneca", "price" => "19.90") }
  end
end
EOF
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto test catalog'
rec "$LOG" 'bin/boto check'
SNAP 05
# ---------- capitulo 6
cd "$WORK/store"
LOG=$WORK/logs/06-business-rules.txt; : > "$LOG"
rec "$LOG" 'bin/boto g operation sales place_order'
rec "$LOG" 'cat apps/sales/operations/place_order.rb'
rec "$LOG" 'bin/boto g schema sales order_input "product_id:integer" "quantity:integer"'
rec "$LOG" 'bin/boto g schema sales order "id:integer" "product_id:integer" "quantity:integer"'
rec "$LOG" 'bin/boto g endpoint sales orders/create'
rec "$LOG" 'cat apps/sales/endpoints/orders/create.rb'
rec "$LOG" 'bin/boto test sales'
printf '\n# passo manual: a regra de negocio (produto existe, quantidade maior que zero) e o endpoint que chama a operation\n' >> "$LOG"
cat > apps/sales/operations/place_order.rb <<'EOF'
# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  def call
    return failure(:product_not_found, "product #{input.product_id} does not exist") unless Sales::ProductRepository.find(input.product_id)
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    Sales::OrderRepository.create(product_id: input.product_id, quantity: input.quantity)
  end
end
EOF
cat > apps/sales/endpoints/orders/create.rb <<'EOF'
# frozen_string_literal: true

class Sales::Orders::Create < Boto::Endpoint
  post "/orders"
  body Sales::OrderInputSchema
  returns Sales::OrderSchema

  def call(body:)
    result = Sales::PlaceOrder.call(body)
    return result.value if result.success?
    not_found(result.failure.message) if result.failure.code == :product_not_found

    unprocessable([{ param: "quantity", message: result.failure.message }])
  end
end
EOF
cat > apps/sales/test/operations/place_order_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::PlaceOrderTest < Minitest::Test
  def test_call
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 2)

      result = Sales::PlaceOrder.call(input)

      assert result.success?
      assert_equal 2, result.value.quantity
    end
  end

  def test_fails_when_the_product_does_not_exist
    input = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    result = Sales::PlaceOrder.call(input)

    assert result.failure?
    assert_equal :product_not_found, result.failure.code
  end

  def test_fails_when_the_quantity_is_not_positive
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 0)

      result = Sales::PlaceOrder.call(input)

      assert_equal :invalid_quantity, result.failure.code
    end
  end
end
EOF
cat > apps/sales/test/endpoints/orders/create_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Orders::CreateTest < Minitest::Test
  def post_order(input)
    Rack::MockRequest.new(APP).post("/orders", input:, "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => "Bearer test-token")
  end

  def test_post_orders
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = post_order(%({"product_id":#{product.id},"quantity":2}))

      assert_equal 200, response.status
      assert_equal 2, JSON.parse(response.body)["quantity"]
    end
  end

  def test_post_orders_for_a_missing_product_is_404
    response = post_order(%({"product_id":999999,"quantity":1}))

    assert_equal 404, response.status
  end

  def test_post_orders_with_zero_quantity_is_422
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = post_order(%({"product_id":#{product.id},"quantity":0}))

      assert_equal 422, response.status
    end
  end
end
EOF
cat > apps/sales/test/schemas/order_input_schema_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::OrderInputSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    input = Sales::OrderInputSchema.coerce("product_id" => 1, "quantity" => 2)

    assert_equal 1, input.product_id
    assert_equal 2, input.quantity
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::OrderInputSchema.coerce("product_id" => 1, "quantity" => "dois") }
  end
end
EOF
cat > apps/sales/test/schemas/order_schema_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::OrderSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    order = Sales::OrderSchema.coerce("id" => 1, "product_id" => 1, "quantity" => 2)

    assert_equal 1, order.id
    assert_equal 2, order.quantity
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::OrderSchema.coerce("id" => "um", "product_id" => 1, "quantity" => 2) }
  end
end
EOF
rec "$LOG" 'bin/boto test sales'
bin/dev > "$WORK/logs/dev-ch6.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/dev), so pelo tempo dos curl\n$ bin/dev &\n' >> "$LOG"
AUTH='-H "Authorization: Bearer dev-token"'
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"product_id\":1,\"quantity\":2}' 127.0.0.1:3000/orders"
c "curl -s -i -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"product_id\":999,\"quantity\":1}' 127.0.0.1:3000/orders"
c "curl -s -i -X POST $AUTH -H \"Content-Type: application/json\" -d '{\"product_id\":1,\"quantity\":0}' 127.0.0.1:3000/orders"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
printf '# saida do bin/dev:\n' >> "$LOG"; cat "$WORK/logs/dev-ch6.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
rec "$LOG" 'bin/boto test'
rec "$LOG" 'bin/boto check'
printf '\n# testes com e sem YJIT (o comando de teste do brief)\n' >> "$LOG"
rec "$LOG" 'RUBY_YJIT_ENABLE=1 bin/boto test'
rec "$LOG" 'env -u RUBY_YJIT_ENABLE bin/boto test'
SNAP 06
echo REPLAY_DONE
