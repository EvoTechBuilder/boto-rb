#!/bin/sh
# Replay dos capitulos 1 a 6 (rodada 2). Requer env.sh e rec.sh em $WORK.
WORK=${WORK:?set WORK to an empty folder}
BOTO_REPO=${BOTO_REPO:?set BOTO_REPO to the boto checkout}
. "$WORK/env.sh"; . "$WORK/rec.sh"
BOTO="ruby -I$BOTO_REPO/gems/boto-rb-cli/lib $BOTO_REPO/gems/boto-rb-cli/exe/boto"
SNAP() { # snap NN: copia a solution (sem banco, log, bundle) para comparar capitulos
  rm -rf "$WORK/snap-$1"; mkdir -p "$WORK/snap-$1"
  tar -C "$WORK/store" --exclude='*.sqlite3*' --exclude='./log' --exclude='./.bundle' --exclude='./tmp' --exclude='node_modules' --exclude='dist' -cf - . | tar -C "$WORK/snap-$1" -xf -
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
rec "$LOG" 'cat libs/catalog/src/models/product.rb'
rec "$LOG" 'cat apps/sales/src/repositories/product_repository.rb'
rec "$LOG" 'cat apps/sales/db/migrations/*_create_products.rb'
rec "$LOG" 'bin/boto g model sales order "product:references" "quantity:integer"'
rec "$LOG" 'cat apps/sales/src/models/order.rb'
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
printf '\n# o boto roda de qualquer pasta da solution: dentro de apps/sales, o projeto padrao e o sales\n' >> "$LOG"
rec "$LOG" 'cd apps/sales && boto test'
printf '\n# isolamento na pratica: uma violacao temporaria na library\n' >> "$LOG"
rec "$LOG" 'printf "%s\n" "# frozen_string_literal: true" "" "class Catalog::Leak" "  REPO = Sales::ProductRepository" "end" > libs/catalog/src/models/leak.rb && cat libs/catalog/src/models/leak.rb'
rec "$LOG" 'bin/boto check'
rec "$LOG" 'rm libs/catalog/src/models/leak.rb'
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
rec "$LOG" 'cat apps/sales/src/endpoints/products/index.rb'
rec "$LOG" 'cat apps/sales/src/endpoints/products/create.rb'
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto g schema sales product_input "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'bin/boto g schema sales product "id:integer" "name:string{120}" "price:decimal{10,2}"'
rec "$LOG" 'cat apps/sales/src/schemas/product_input_schema.rb'
rec "$LOG" 'cat apps/sales/src/schemas/product_schema.rb'
rec "$LOG" 'bin/boto g endpoint sales products/index --force'
rec "$LOG" 'bin/boto g endpoint sales products/show --force'
rec "$LOG" 'bin/boto g endpoint sales products/create --force'
rec "$LOG" 'cat apps/sales/src/endpoints/products/create.rb'
printf '\n# passo manual: o corpo de cada endpoint (o gerador deixa NotImplementedError)\n' >> "$LOG"
cat > apps/sales/src/endpoints/products/index.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
EOF
cat > apps/sales/src/endpoints/products/show.rb <<'EOF'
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
cat > apps/sales/src/endpoints/products/create.rb <<'EOF'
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
rec "$LOG" 'cat apps/sales/src/endpoints/products/show.rb'
rec "$LOG" 'cat apps/sales/src/endpoints/products/create.rb'
rec "$LOG" 'cat apps/sales/src/endpoints/products/index.rb'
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
rec "$LOG" 'cat apps/sales/src/operations/place_order.rb'
rec "$LOG" 'bin/boto g schema sales order_input "product_id:integer" "quantity:integer"'
rec "$LOG" 'bin/boto g schema sales order "id:integer" "product_id:integer" "quantity:integer"'
rec "$LOG" 'bin/boto g endpoint sales orders/create'
rec "$LOG" 'cat apps/sales/src/endpoints/orders/create.rb'
rec "$LOG" 'bin/boto test sales'
printf '\n# passo manual: a regra de negocio (produto existe, quantidade maior que zero) e o endpoint que chama a operation\n' >> "$LOG"
cat > apps/sales/src/operations/place_order.rb <<'EOF'
# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  def call
    return failure(:product_not_found, "product #{input.product_id} does not exist") unless Sales::ProductRepository.find(input.product_id)
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    Sales::OrderRepository.create(product_id: input.product_id, quantity: input.quantity)
  end
end
EOF
cat > apps/sales/src/endpoints/orders/create.rb <<'EOF'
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
# ---------- capitulo 7
cd "$WORK/store"
LOG=$WORK/logs/07-testing.txt; : > "$LOG"
rec "$LOG" 'bin/boto help test'
rec "$LOG" 'bin/boto test sales'
printf '\n# passo manual: um teste que chama o endpoint direto, com call (sem servidor e sem Rack)\n' >> "$LOG"
cat > apps/sales/test/endpoints/products/show_call_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowCallTest < Minitest::Test
  def test_call_returns_the_product
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::Products::Show.new.call(id: product.id).name
    end
  end

  def test_call_raises_not_found_for_a_missing_product
    assert_raises(Boto::Error::NotFound) { Sales::Products::Show.new.call(id: 999_999) }
  end
end
EOF
rec "$LOG" 'cat apps/sales/test/endpoints/products/show_call_test.rb'
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto test'
printf '\n# testes com e sem YJIT\n' >> "$LOG"
rec "$LOG" 'RUBY_YJIT_ENABLE=1 bin/boto test'
rec "$LOG" 'env -u RUBY_YJIT_ENABLE bin/boto test'
SNAP 07
# ---------- capitulo 8
cd "$WORK/store"
LOG=$WORK/logs/08-authentication.txt; : > "$LOG"
rec "$LOG" 'cat apps/sales/config/plugins.rb'
rec "$LOG" 'cat apps/sales/config/environments/development/plugins.rb'
rec "$LOG" 'cat apps/sales/config/environments/test/plugins.rb'
rec "$LOG" 'cat apps/sales/src/endpoints/products/index.rb'
bin/dev > "$WORK/logs/dev-ch8.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/dev), so pelo tempo dos curl\n$ bin/dev &\n' >> "$LOG"
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 127.0.0.1:3000/health/live"
c "curl -s -i 127.0.0.1:3000/products/1"
c "curl -s -i -H \"Authorization: Bearer dev-token\" 127.0.0.1:3000/products/1"
c "curl -s -i -H \"Authorization: Bearer token-errado\" 127.0.0.1:3000/products/1"
c "curl -s -i -X POST -H \"Content-Type: application/json\" -d '{\"product_id\":1,\"quantity\":1}' 127.0.0.1:3000/orders"
printf '\n# passo manual: a listagem de produtos e publica, com skip :auth no endpoint\n' >> "$LOG"
c "curl -s -i 127.0.0.1:3000/products"
cat > apps/sales/src/endpoints/products/index.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  skip :auth
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
EOF
rec "$LOG" 'cat apps/sales/src/endpoints/products/index.rb'
sleep 2
c "curl -s -i 127.0.0.1:3000/products"
c "curl -s -i 127.0.0.1:3000/products/1"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
printf '# saida do bin/dev:\n' >> "$LOG"; cat "$WORK/logs/dev-ch8.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
printf '\n# passo manual: testes do 401 sem token e da listagem publica\n' >> "$LOG"
cat > apps/sales/test/endpoints/products/index_auth_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::IndexAuthTest < Minitest::Test
  def test_get_products_without_token_is_public
    response = Rack::MockRequest.new(APP).get("/products")

    assert_equal 200, response.status
  end
end
EOF
cat > apps/sales/test/endpoints/orders/create_auth_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Orders::CreateAuthTest < Minitest::Test
  def test_post_orders_without_token_is_401
    response = Rack::MockRequest.new(APP).post("/orders", input: %({"product_id":1,"quantity":1}), "CONTENT_TYPE" => "application/json")

    assert_equal 401, response.status
  end
end
EOF
rec "$LOG" 'bin/boto test sales'
rec "$LOG" 'bin/boto check'
SNAP 08
# ---------- capitulo 9
cd "$WORK/store"
LOG=$WORK/logs/09-frontend.txt; : > "$LOG"
rec "$LOG" 'bin/boto help add'
rec "$LOG" 'bin/boto add spa storefront --refs sales'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'cat Botofile'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'cat apps/storefront/config/plugins.rb'
rec "$LOG" 'cat apps/storefront/package.json'
rec "$LOG" 'cd apps/storefront && timeout 500 npm install'
rec "$LOG" 'cd "$WORK/store" && bin/boto client'
rec "$LOG" 'cd "$WORK/store" && bin/boto client --check'
printf '\n# passo manual: a pagina lista os produtos com o cliente gerado (sales.productsIndex), entao o build depende do contrato\n' >> "$LOG"
cat > apps/storefront/src/App.tsx <<'EOF'
import { useEffect, useState } from "react";
import { sales } from "./api/sales/client";
import type { ProductSchema } from "./api/sales/types";

export function App() {
  const [products, setProducts] = useState<ProductSchema[]>([]);

  useEffect(() => {
    sales.productsIndex().then(setProducts);
  }, []);

  return (
    <main>
      <h1>storefront</h1>
      <ul>
        {products.map((product) => (
          <li key={product.id}>
            {product.name} - {product.price}
          </li>
        ))}
      </ul>
    </main>
  );
}
EOF
rec "$LOG" 'cat apps/storefront/src/App.tsx'
rec "$LOG" 'cd apps/storefront && timeout 300 npm run build'
printf '\n# passo manual: mudanca de contrato. Renomeio name para title no schema e regenero o cliente; o build tem que falhar\n' >> "$LOG"
rec "$LOG" 'cat apps/sales/src/schemas/product_schema.rb'
cat > apps/sales/src/schemas/product_schema.rb <<'EOF'
# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :title, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
EOF
rec "$LOG" 'bin/boto client'
rec "$LOG" 'grep -n "title\|name" apps/storefront/src/api/sales/types.ts'
rec "$LOG" 'cd apps/storefront && timeout 300 npm run build'
printf '\n# passo manual: volto ao contrato anterior (name), regenero o cliente e o build passa de novo\n' >> "$LOG"
cat > apps/sales/src/schemas/product_schema.rb <<'EOF'
# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
EOF
rec "$LOG" 'bin/boto client'
rec "$LOG" 'bin/boto client --check'
rec "$LOG" 'cd apps/storefront && timeout 300 npm run build'
SNAP 09
# ---------- capitulo 10
cd "$WORK/store"
LOG=$WORK/logs/10-gateway.txt; : > "$LOG"
rec "$LOG" 'bin/boto help add'
printf '\n# o template gateway vem da gem boto-rb-gateway, que nao esta no Gemfile da solution: instalo pelo CLI antes do add\n' >> "$LOG"
rec "$LOG" 'bin/boto templates install boto-rb-gateway'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'bin/boto templates list'
rec "$LOG" 'bin/boto add gateway gateway --refs sales,storefront'
rec "$LOG" 'cat apps/gateway/Gemfile'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'cat Botofile'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'cat apps/gateway/config/plugins.rb'
printf '\n# passo manual: o painel e o monitor vem da gem boto-rb-management-ui; adiciono ao Gemfile da raiz e rodo o boto bundle\n' >> "$LOG"
ruby -i -pe 'print "gem \"boto-rb-management-ui\"\n\n" if $_.start_with?("# Gems of each project")' Gemfile
rec "$LOG" 'cat Gemfile'
rec "$LOG" 'bin/boto bundle'
for run in 1 2 3; do
  printf '\n# checagem da solution inteira, rodada %s de 3\n' "$run" >> "$LOG"
  rec "$LOG" 'bin/boto check'
done
bin/dev > "$WORK/logs/dev-ch10.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/dev), so pelo tempo dos curl\n$ bin/dev &\n' >> "$LOG"
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 127.0.0.1:3000/"
c "curl -s -i 127.0.0.1:3000/sales/products"
c "curl -s -i -H \"Authorization: Bearer dev-token\" 127.0.0.1:3000/sales/products/1"
c "curl -s -i --retry 30 --retry-delay 1 127.0.0.1:3000/storefront/"
c "curl -s -i 127.0.0.1:3000/storefront/_boto/telemetry.json"
c "curl -s -o /dev/null -w '%{http_code} %{content_type}\\n' 127.0.0.1:3900/"
c "curl -s 127.0.0.1:3900/services.json"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev (o pai; o Vite, os servicos e o management UI sao filhos dele)\n' "$PID" >> "$LOG"
printf '# saida do bin/dev:\n' >> "$LOG"; cat "$WORK/logs/dev-ch10.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta do gateway depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
printf '$ lsof -nP -iTCP -sTCP:LISTEN | grep -E "ruby|node"   # processos ruby/node ainda escutando (vazio = nenhum)\n' >> "$LOG"; lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | grep -E "ruby|node" | sed "s/$(id -un)/user/g" >> "$LOG"; echo >> "$LOG"
SNAP 10
# ---------- capitulo 11
cd "$WORK/store"
LOG=$WORK/logs/11-deploy.txt; : > "$LOG"
rec "$LOG" 'bin/boto help deploy'
rec "$LOG" 'rm -rf "$WORK/deploy/sales" && bin/boto deploy prepare sales --out "$WORK/deploy/sales"'
rec "$LOG" 'ls -l "$WORK/deploy/sales"'
rec "$LOG" 'find "$WORK/deploy/sales" -path "*/vendor" -prune -o -type f -print | sort'
rec "$LOG" 'cat "$WORK/deploy/sales/Botofile"'
rec "$LOG" 'cat "$WORK/deploy/sales/Gemfile.projects"'
rec "$LOG" 'cat "$WORK/deploy/sales/.bundle/config"'
rec "$LOG" 'find "$WORK/deploy/sales" -name "*.sqlite3" | wc -l'
rec "$LOG" 'timeout 30 docker info --format "{{.ServerVersion}}"'
printf '$ timeout 900 docker build --progress=plain -f apps/sales/Dockerfile -t store-sales-tutorial .   # do raiz da solution\n' >> "$LOG"
timeout 900 docker build --progress=plain -f apps/sales/Dockerfile -t store-sales-tutorial . >> "$LOG" 2>&1; printf '# exit %s\n\n' "$?" >> "$LOG"
rec "$LOG" 'timeout 30 docker image ls store-sales-tutorial'
SNAP 11
# ---------- capitulo 12
cd "$WORK/store"
LOG=$WORK/logs/12-server-rendered-pages.txt; : > "$LOG"
rec "$LOG" 'bin/boto help add'
rec "$LOG" 'bin/boto add web backoffice'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'cat Botofile'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'find apps/backoffice -type f | sort'
rec "$LOG" 'cat apps/backoffice/config/plugins.rb'
rec "$LOG" 'cat apps/backoffice/src/endpoints/home/index.rb'
rec "$LOG" 'cat apps/backoffice/src/views/home/index.html.erb'
rec "$LOG" 'bin/boto g view backoffice products/index'
rec "$LOG" 'bin/boto g component backoffice stock_badge "count:integer"'
printf '\n# passo manual: a view lista os produtos e o componente ganha uma acao (o gerador deixa flunk e um <div></div>)\n' >> "$LOG"
cat > apps/backoffice/src/endpoints/products/index.rb <<'EOF'
# frozen_string_literal: true

# A page with a fixed list of products: each row renders a stock badge with its own count.
class Backoffice::Products::Index < Boto::PageEndpoint
  get "/products"

  computed def products = [{ name: "Caneca", stock: 4 }, { name: "Camiseta", stock: 0 }]
end
EOF
cat > apps/backoffice/src/views/products/index.html.erb <<'EOF'
<h1>Products</h1>
<ul>
  <% products.each do |product| %>
    <li><%= product[:name] %> <boto-stock-badge [count]="product[:stock]"></boto-stock-badge></li>
  <% end %>
</ul>
EOF
cat > apps/backoffice/src/components/stock_badge.rb <<'EOF'
# frozen_string_literal: true

# A badge with the stock count and an action that restocks it in the browser, with no page reload.
class Backoffice::Components::StockBadge < Boto::Component
  selector "boto-stock-badge"
  state :count, Integer

  arg :by, Integer
  action def restock(by:)
    self.count = count + by
  end
end
EOF
cat > apps/backoffice/src/views/_components/stock_badge.html.erb <<'EOF'
<span>Stock: <%= count %></span>
<button (click)="restock(by: 1)">Restock</button>
EOF
cat > apps/backoffice/test/endpoints/products/index_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Backoffice::Products::IndexTest < Minitest::Test
  def test_get_products
    response = Rack::MockRequest.new(APP).get("/products", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Caneca"
    assert_includes response.body, "Stock: 4"
  end
end
EOF
cat > apps/backoffice/test/components/stock_badge_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Backoffice::Components::StockBadgeTest < Minitest::Test
  def test_restock_adds_to_the_count
    badge = Backoffice::Components::StockBadge.build(count: 2)

    badge.restock(by: 1)

    assert_equal 3, badge.count
  end
end
EOF
rec "$LOG" 'cat apps/backoffice/src/endpoints/products/index.rb'
rec "$LOG" 'cat apps/backoffice/src/views/products/index.html.erb'
rec "$LOG" 'cat apps/backoffice/src/components/stock_badge.rb'
rec "$LOG" 'cat apps/backoffice/src/views/_components/stock_badge.html.erb'
rec "$LOG" 'bin/boto test backoffice'
rec "$LOG" 'bin/boto check backoffice'
# o POST de uma acao precisa do token CSRF, do cookie da sessao e dos snapshots, que vem do HTML da pagina
cat > "$WORK/action.sh" <<'EOF'
#!/bin/sh
# Pede a pagina de produtos e manda o clique "Restock" do primeiro componente, com o token e os snapshots dela.
J=$(mktemp)
PAGE=$(curl -s -c "$J" -b "$J" 127.0.0.1:3000/products)
TOKEN=$(printf '%s\n' "$PAGE" | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p')
VIEW=$(printf '%s\n' "$PAGE" | sed -n 's/.*<boto-view [^>]*data-snapshot="\([^"]*\)".*/\1/p')
BADGE=$(printf '%s\n' "$PAGE" | sed -n 's/.*data-path="boto-stock-badge:0.0" data-snapshot="\([^"]*\)".*/\1/p')
curl -s -i -b "$J" -c "$J" -X POST -H 'content-type: application/json' -H 'accept: application/json' \
  -H "X-CSRF-Token: $TOKEN" \
  --data "{\"v\":1,\"kind\":\"action\",\"view\":\"$VIEW\",\"path\":[\"boto-stock-badge:0.0\"],\"component\":\"$BADGE\",\"changed\":{},\"action\":\"restock\",\"args\":{\"by\":1}}" \
  127.0.0.1:3000/_boto/web
echo
rm -f "$J"
EOF
rec "$LOG" 'cat "$WORK/action.sh"'
# o boto run grava o BOTO_SECRET_KEY no .env.development.local do projeto; o valor sai mascarado na sanitizacao
cd "$WORK/store"
bin/boto run backoffice > "$WORK/logs/run-ch12.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/boto run backoffice), so pelo tempo dos curl e do script\n$ bin/boto run backoffice &\n' >> "$LOG"
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 127.0.0.1:3000/products"
c 'sh "$WORK/action.sh"'
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o boto run\n' "$PID" >> "$LOG"
printf '# saida do boto run (stdout e stderr):\n' >> "$LOG"; cat "$WORK/logs/run-ch12.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3000 -sTCP:LISTEN   # porta depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3000 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
SNAP 12
# sanitiza os logs: caminhos desta maquina viram $WORK e $BOTO_REPO, e o dono de ls -l vira user
for f in "$WORK"/logs/*.txt; do
  sed -e "s#$WORK#\$WORK#g" -e "s#$BOTO_REPO#\$BOTO_REPO#g" -e "s/ $(id -un)  / user  /g" \
    -e 's/BOTO_SECRET_KEY=[0-9a-f]*/BOTO_SECRET_KEY=<valor>/g' \
    -e 's/<meta name="csrf-token" content="[^"]*"/<meta name="csrf-token" content="<token>"/g' \
    -e 's/_backoffice_session=[^;]*/_backoffice_session=<cookie>/g' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done
echo REPLAY_DONE
