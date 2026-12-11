pipeline {
  agent any
  options { timeout(time: 30, unit: 'MINUTES') }
  environment {
    AWS_REGION  = 'us-east-1'
    CLUSTER     = 'eks-shopops'
    AWS_ACCOUNT = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim()
    REGISTRY    = "${AWS_ACCOUNT}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    IMAGE       = "${REGISTRY}/retail-ui:${BUILD_NUMBER}"
  }
  stages {
    stage('Build Docker Image') {
      steps { sh 'docker build -t $IMAGE src/ui' }
    }
    stage('Trivy Security Scan') {
      steps {
        sh 'TMPDIR=/var/tmp trivy image --scanners vuln --severity HIGH,CRITICAL --exit-code 0 --no-progress $IMAGE'
      }
    }
    stage('Push to Amazon ECR') {
      steps {
        sh '''
          aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY
          docker push $IMAGE
        '''
      }
    }
    stage('Deploy to Amazon EKS') {
      environment { KUBECONFIG = "${env.WORKSPACE}/kubeconfig-ci" }
      steps {
        withCredentials([string(credentialsId: 'k8s-deployer-token', variable: 'K8S_TOKEN')]) {
          sh '''
            ENDPOINT=$(aws eks describe-cluster --name $CLUSTER --region $AWS_REGION --query cluster.endpoint --output text)
            aws eks describe-cluster --name $CLUSTER --region $AWS_REGION --query cluster.certificateAuthority.data --output text | base64 -d > ca.crt
            kubectl config set-cluster eks --server=$ENDPOINT --certificate-authority=ca.crt --embed-certs=true
            kubectl config set-credentials deployer --token=$K8S_TOKEN
            kubectl config set-context ci --cluster=eks --user=deployer --namespace=retail
            kubectl config use-context ci
            kubectl set image deployment/ui ui=$IMAGE -n retail
            kubectl rollout status deployment/ui -n retail --timeout=180s
          '''
        }
      }
      post {
        failure { sh 'kubectl rollout undo deployment/ui -n retail || true' }
      }
    }
  }
  post { always { cleanWs() } }
}
