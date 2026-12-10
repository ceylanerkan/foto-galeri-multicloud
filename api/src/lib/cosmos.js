import { CosmosClient } from '@azure/cosmos';
import { DefaultAzureCredential } from '@azure/identity';

let container;

/** Cosmos DB'ye anahtarsiz baglanir: Azure'da Function App'in managed identity'si kullanilir. */
export function photosContainer() {
  if (!container) {
    const client = new CosmosClient({
      endpoint: process.env.COSMOS_ENDPOINT,
      aadCredentials: new DefaultAzureCredential(),
    });
    container = client.database(process.env.COSMOS_DATABASE).container(process.env.COSMOS_CONTAINER);
  }
  return container;
}
