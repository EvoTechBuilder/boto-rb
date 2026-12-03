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
