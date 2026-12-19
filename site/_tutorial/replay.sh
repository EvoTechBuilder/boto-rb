#!/bin/sh
# Replay dos capitulos 1 a 11. Requer env.sh e rec.sh em $WORK.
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
    Sales::ProductRepository.test_transaction do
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
    Sales::OrderRepository.test_transaction do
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
  repository :product_repository
  get "/products"
  returns [Sales::ProductSchema]

  def call
    product_repository.all
  end
end
EOF
cat > apps/sales/src/endpoints/products/show.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  repository :product_repository
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    product_repository.find(id) or not_found
  end
end
EOF
cat > apps/sales/src/endpoints/products/create.rb <<'EOF'
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  repository :product_repository
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    product_repository.create(**body.to_h)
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
    Sales::ProductRepository.test_transaction do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_includes JSON.parse(response.body).map { it["name"] }, "Caneca"
    end
  end
end
EOF
cat > apps/sales/test/endpoints/products/show_test.rb <<'EOF'
# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowTest < Minitest::Test
  def test_get_products_id
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = Rack::MockRequest.new(APP).get("/products/#{product.id}", "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Caneca", JSON.parse(response.body)["name"]
    end
  end

  def test_get_missing_product_is404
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
    Sales::ProductRepository.test_transaction do
      input = %({"name":"Camiseta","price":"49.90"})

      response = Rack::MockRequest.new(APP).post("/products",
                                                 input:,
                                                 "CONTENT_TYPE" => "application/json",
                                                 "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Camiseta", JSON.parse(response.body)["name"]
    end
  end

  def test_post_invalid_product_is422
    response = Rack::MockRequest.new(APP).post("/products",
                                               input: %({"price":"abc"}),
                                               "CONTENT_TYPE" => "application/json",
                                               "HTTP_AUTHORIZATION" => "Bearer test-token")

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
  repositories :product_repository, :order_repository

  def call
    unless product_repository.find(input.product_id)
      return failure(:product_not_found,
                     "product #{input.product_id} does not exist")
    end
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    order_repository.create(product_id: input.product_id, quantity: input.quantity)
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
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 2)

      result = Sales::PlaceOrder.call(input)

      assert_predicate result, :success?
      assert_equal 2, result.value.quantity
    end
  end

  def test_fails_when_the_product_does_not_exist
    input = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    result = Sales::PlaceOrder.call(input)

    assert_predicate result, :failure?
    assert_equal :product_not_found, result.failure.code
  end

  def test_fails_when_the_quantity_is_not_positive
    Sales::ProductRepository.test_transaction do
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
    Rack::MockRequest.new(APP).post("/orders", input:, "CONTENT_TYPE" => "application/json",
                                               "HTTP_AUTHORIZATION" => "Bearer test-token")
  end

  def test_post_orders
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = post_order(%({"product_id":#{product.id},"quantity":2}))

      assert_equal 200, response.status
      assert_equal 2, JSON.parse(response.body)["quantity"]
    end
  end

  def test_post_orders_for_a_missing_product_is404
    response = post_order(%({"product_id":999999,"quantity":1}))

    assert_equal 404, response.status
  end

  def test_post_orders_with_zero_quantity_is422
    Sales::ProductRepository.test_transaction do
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
    Sales::ProductRepository.test_transaction do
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
  repository :product_repository
  get "/products"
  skip :auth
  returns [Sales::ProductSchema]

  def call
    product_repository.all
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
printf '\n# passo manual: Rack::ConditionalGet e Rack::ETag com plugin.rack, logo depois do :health\n' >> "$LOG"
ruby -i -pe 'print %(  # Answers 304 Not Modified when the client already has the response (If-None-Match with the ETag).\n  plugin.rack Rack::ConditionalGet\n  plugin.rack Rack::ETag\n) if $_.include?("# The cors plugin")' apps/sales/config/plugins.rb
rec "$LOG" 'cat apps/sales/config/plugins.rb'
bin/dev > "$WORK/logs/dev-ch8-rack.log" 2>&1 &
PID=$!
printf '\n$ bin/dev &\n' >> "$LOG"
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 127.0.0.1:3000/products"
ETAG=$(curl -s -D - -o /dev/null 127.0.0.1:3000/products | sed -n 's/^etag: //Ip' | tr -d '\r')
c "curl -s -i -H 'If-None-Match: $ETAG' 127.0.0.1:3000/products"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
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
  def test_post_orders_without_token_is401
    response = Rack::MockRequest.new(APP).post("/orders", input: %({"product_id":1,"quantity":1}),
                                                          "CONTENT_TYPE" => "application/json")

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
rec "$LOG" 'bin/boto add web storefront --refs sales'
rec "$LOG" 'bin/boto bundle'
rec "$LOG" 'cat Botofile'
rec "$LOG" 'cat Gemfile.projects'
rec "$LOG" 'find apps/storefront -type f | sort'
rec "$LOG" 'cat apps/storefront/config/plugins.rb'
rec "$LOG" 'cat apps/storefront/src/endpoints/home/index.rb'
rec "$LOG" 'cat apps/storefront/src/views/home/index.rb'
rec "$LOG" 'cat apps/storefront/src/views/home/index.html.erb'
rec "$LOG" 'bin/boto g view storefront products/index'
rec "$LOG" 'bin/boto g component storefront buy_button "product_id:integer"'
printf '\n# passo manual: o endpoint lê os produtos do sales; a view só monta o retorno; o botão chama um endpoint (o do pedido), e o pedido passa pela operation (o gerador deixa flunk, um placeholder e um schema vazio)\n' >> "$LOG"
rec "$LOG" 'rm apps/storefront/src/schemas/products/index_schema.rb && rmdir apps/storefront/src/schemas/products'
mkdir -p apps/storefront/src/endpoints/orders apps/storefront/test/endpoints/orders
cat > apps/storefront/src/endpoints/products/index.rb <<'EOF2'
# frozen_string_literal: true

# The store's product list: the products come from the sales repository, and the view mounts them.
class Storefront::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call = Sales::ProductRepository.all(order: :id).map(&:to_h)
end
EOF2
cat > apps/storefront/src/views/products/index.rb <<'EOF2'
# frozen_string_literal: true

# Mounts the products the endpoint returns. It holds no data source: the list comes from the endpoint.
class Storefront::Views::Products::Index < Boto::View
  state :products, [Sales::ProductSchema], default: [], readonly: true

  def mount(products)
    self.products = products
  end
end
EOF2
cat > apps/storefront/src/views/products/index.html.erb <<'EOF2'
<h1>Products</h1>
<ul>
  <% products.each do |product| %>
    <li><%= product.name %> - <%= product.price %> <boto-buy-button [product_id]="product.id"></boto-buy-button></li>
  <% end %>
</ul>
EOF2
cat > apps/storefront/src/endpoints/orders/create.rb <<'EOF2'
# frozen_string_literal: true

# Places an order for the storefront: the sales operation does the work. A button calls it in process, so it has
# no :auth of its own (the sales endpoint needs a token, and the browser has none to send).
class Storefront::Orders::Create < Boto::Endpoint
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
EOF2
cat > apps/storefront/src/components/buy_button.rb <<'EOF2'
# frozen_string_literal: true

# A buy button: the action calls the endpoint that places the order, with no page reload.
class Storefront::Components::BuyButton < Boto::Component
  selector "boto-buy-button"
  prop :product_id, Integer
  state :message, String, default: ""

  action def buy
    order = call_endpoint(Storefront::Orders::Create, body: { product_id:, quantity: 1 })
    self.message = "Order #{order[:id]} placed"
  rescue Boto::View::EndpointError => e
    self.message = e.messages.first
  end
end
EOF2
cat > apps/storefront/src/views/_components/buy_button.html.erb <<'EOF2'
<button (click)="buy">Buy</button>
<span><%= message %></span>
EOF2
cat >> apps/storefront/test/test_helper.rb <<'EOF2'
# The products endpoint reads the products through the sales repository: booting sales connects its test database.
BOOT.app("sales", env_name: "test")
EOF2
cat > apps/storefront/test/endpoints/products/index_test.rb <<'EOF2'
# frozen_string_literal: true

require "test_helper"

class Storefront::Products::IndexTest < Minitest::Test
  def test_get_products
    Sales::ProductRepository.test_transaction do
      Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      names = Storefront::Products::Index.new.call.map { it[:name] }

      assert_includes names, "Caneca"
    end
  end
end
EOF2
cat > apps/storefront/test/endpoints/orders/create_test.rb <<'EOF2'
# frozen_string_literal: true

require "test_helper"

class Storefront::Orders::CreateTest < Minitest::Test
  def test_create_places_an_order
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      body = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 1)

      order = Storefront::Orders::Create.new.call(body:)

      refute_nil order.id
    end
  end

  def test_create_a_missing_product_is_not_found
    body = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    error = assert_raises(Boto::Error::NotFound) { Storefront::Orders::Create.new.call(body:) }

    assert_equal "product 999999 does not exist", error.message
  end
end
EOF2
cat > apps/storefront/test/views/products/index_test.rb <<'EOF2'
# frozen_string_literal: true

require "test_helper"

class Storefront::Views::Products::IndexTest < Minitest::Test
  def test_mount_renders_the_products
    products = [{ id: 1, name: "Caneca", price: BigDecimal("19.90") }]

    html = Boto::Component.render(Storefront::Views::Products::Index.build(products))

    assert_includes html, "Caneca - 19.9"
  end
end
EOF2
cat > apps/storefront/test/components/buy_button_test.rb <<'EOF2'
# frozen_string_literal: true

require "test_helper"

class Storefront::Components::BuyButtonTest < Minitest::Test
  # Stands for the app's invoker: it answers with the endpoint's return, or raises the error it is given.
  class Invoker
    attr_reader :calls

    def initialize(answer)
      @answer = answer
      @calls = []
    end

    def call(klass, **params)
      @calls << [klass, params]
      raise @answer if @answer.is_a?(Exception)

      @answer
    end
  end

  def test_buy_places_an_order
    invoker = Invoker.new({ id: 7 })
    button = Storefront::Components::BuyButton.build(product_id: 1, invoker:)

    button.buy

    assert_equal "Order 7 placed", button.message
    assert_equal [[Storefront::Orders::Create, { body: { product_id: 1, quantity: 1 } }]], invoker.calls
  end

  def test_buy_a_missing_product_shows_the_failure
    invoker = Invoker.new(Boto::Error::NotFound.new("product 999999 does not exist"))
    button = Storefront::Components::BuyButton.build(product_id: 999_999, invoker:)

    button.buy

    assert_equal "product 999999 does not exist", button.message
  end
end
EOF2
rec "$LOG" 'cat apps/storefront/src/endpoints/products/index.rb'
rec "$LOG" 'cat apps/storefront/src/views/products/index.rb'
rec "$LOG" 'cat apps/storefront/src/views/products/index.html.erb'
rec "$LOG" 'cat apps/storefront/src/endpoints/orders/create.rb'
rec "$LOG" 'cat apps/storefront/src/components/buy_button.rb'
rec "$LOG" 'cat apps/storefront/src/views/_components/buy_button.html.erb'
rec "$LOG" 'cat apps/storefront/test/test_helper.rb'
rec "$LOG" 'cat apps/storefront/test/endpoints/products/index_test.rb'
rec "$LOG" 'cat apps/storefront/test/endpoints/orders/create_test.rb'
rec "$LOG" 'cat apps/storefront/test/views/products/index_test.rb'
rec "$LOG" 'cat apps/storefront/test/components/buy_button_test.rb'
printf '\n# passo manual: o logo do Boto no layout (as imagens ficam em src/assets, e o layout pede o caminho com asset_path)\n' >> "$LOG"
rec "$LOG" 'for f in boto-logo.svg boto-logo-dark.svg boto-mark.png; do curl -fsSL -o "apps/storefront/src/assets/$f" "https://raw.githubusercontent.com/EvoTechBuilder/boto-rb/main/site/assets/$f"; done'
cat > apps/storefront/src/views/_layouts/application.html.erb <<'EOF2'
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title><%= title %></title>
<link rel="icon" type="image/png" href="<%= asset_path("boto-mark.png") %>">
<%== boto_head %>
</head>
<body>
<header>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="<%= asset_path("boto-logo-dark.svg") %>">
    <img src="<%= asset_path("boto-logo.svg") %>" alt="Boto" height="40">
  </picture>
</header>
<%== yield %>
</body>
</html>
EOF2
rec "$LOG" 'ls apps/storefront/src/assets'
rec "$LOG" 'cat apps/storefront/src/views/_layouts/application.html.erb'
rec "$LOG" 'bin/boto test storefront'
rec "$LOG" 'bin/boto check'
# o POST de uma acao precisa do token CSRF, do cookie da sessao e dos snapshots, que vem do HTML da pagina
cat > "$WORK/action.sh" <<'EOF2'
#!/bin/sh
# Asks for the products page and sends the "Buy" click of the first button, with the page's token and snapshots.
J=$(mktemp)
PAGE=$(curl -s -c "$J" -b "$J" -H "accept: text/html" 127.0.0.1:3001/products)
TOKEN=$(printf '%s\n' "$PAGE" | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p')
VIEW=$(printf '%s\n' "$PAGE" | sed -n 's/.*<boto-view [^>]*data-snapshot="\([^"]*\)".*/\1/p')
BUTTON=$(printf '%s\n' "$PAGE" | sed -n 's/.*data-path="boto-buy-button:0.0" data-snapshot="\([^"]*\)".*/\1/p')
curl -s -i -b "$J" -c "$J" -X POST -H 'content-type: application/json' -H 'accept: application/json' \
  -H "X-CSRF-Token: $TOKEN" \
  --data "{\"v\":1,\"kind\":\"action\",\"view\":\"$VIEW\",\"path\":[\"boto-buy-button:0.0\"],\"component\":\"$BUTTON\",\"changed\":{},\"action\":\"buy\",\"args\":{}}" \
  127.0.0.1:3001/_boto/web
echo
rm -f "$J"
EOF2
rec "$LOG" 'cat "$WORK/action.sh"'
# o boto run grava o BOTO_SECRET_KEY no .env.development.local do storefront; o valor sai mascarado na sanitizacao
bin/dev > "$WORK/logs/dev-ch9.log" 2>&1 &
PID=$!
printf '\n# servidor em segundo plano (bin/dev), so pelo tempo dos curl e do script\n$ bin/dev &\n' >> "$LOG"
c "curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -H \"accept: text/html\" 127.0.0.1:3001/products"
IMG=$(curl -s -H 'accept: text/html' 127.0.0.1:3001/products | sed -n 's/.*<img src="\([^"]*\)".*/\1/p')
c "curl -s -I 127.0.0.1:3001$IMG"
c 'sh "$WORK/action.sh"'
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev\n' "$PID" >> "$LOG"
printf '# saida do bin/dev (stdout e stderr):\n' >> "$LOG"; cat "$WORK/logs/dev-ch9.log" >> "$LOG"; echo >> "$LOG"
sleep 2; printf '$ lsof -nP -iTCP:3001 -sTCP:LISTEN   # porta do storefront depois de encerrar\n' >> "$LOG"; lsof -nP -iTCP:3001 -sTCP:LISTEN >> "$LOG" 2>&1; printf '# exit %s (1 = porta livre)\n\n' "$?" >> "$LOG"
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
c 'curl -s -i -H "accept: text/html" 127.0.0.1:3000/storefront/products'
c "curl -s -o /dev/null -w '%{http_code} %{content_type}\\n' 127.0.0.1:3900/"
c "curl -s 127.0.0.1:3900/services.json"
kill $PID; wait $PID 2>/dev/null
printf '$ kill %s   # encerra o bin/dev (o pai; os servicos e o management UI sao filhos dele)\n' "$PID" >> "$LOG"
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
# sanitiza os logs: caminhos desta maquina viram $WORK e $BOTO_REPO, e o dono de ls -l vira user
for f in "$WORK"/logs/*.txt; do
  sed -e "s#$WORK#\$WORK#g" -e "s#$BOTO_REPO#\$BOTO_REPO#g" -e "s/ $(id -un)  / user  /g" \
    -e 's/BOTO_SECRET_KEY=[0-9a-f]*/BOTO_SECRET_KEY=<valor>/g' \
    -e 's/<meta name="csrf-token" content="[^"]*"/<meta name="csrf-token" content="<token>"/g' \
    -e 's/_storefront_session=[^;]*/_storefront_session=<cookie>/g' \
    -e 's/data-snapshot="[^"]*"/data-snapshot="..."/g' \
    -e 's/"view":"[^"]*"/"view":"..."/g' -e 's/"component":"[^"]*"/"component":"..."/g' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done
# o exemplo examples/store e a solution do fim do capitulo 11, sem banco, log, bundle, build e segredos; o README e o
# script/ (a fumaca da CI) ficam
find "$BOTO_REPO/examples/store" -mindepth 1 -maxdepth 1 ! -name README.md ! -name script -exec rm -rf {} + 2>/dev/null
mkdir -p "$BOTO_REPO/examples/store"
tar -C "$WORK/store" --exclude='*.sqlite3*' --exclude='log' --exclude='./.bundle' --exclude='tmp' --exclude='node_modules' \
  --exclude='dist' --exclude='.env*' --exclude='*.key' -cf - . | tar -C "$BOTO_REPO/examples/store" -xf -
echo REPLAY_DONE
