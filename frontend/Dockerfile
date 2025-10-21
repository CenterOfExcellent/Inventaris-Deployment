# Stage 1: Build
FROM node:18 AS builder

WORKDIR /app

# Copy and install dependencies
COPY package*.json ./
RUN npm install

# Copy all project files
COPY . .

# Build the production version of the app
RUN npm run build

# Stage 2: Run
FROM node:18-slim AS runner

WORKDIR /app

# Copy only necessary files from build stage
COPY --from=builder /app/package*.json ./
COPY --from=builder /app/.next .next
COPY --from=builder /app/public public
COPY --from=builder /app/node_modules node_modules
COPY --from=builder /app/next.config.ts ./
COPY --from=builder /app/tsconfig.json ./

# Set environment variable (optional)
ENV NODE_ENV production

# Expose frontend port
EXPOSE 3002

# Start the production server
CMD ["npm", "start"]
